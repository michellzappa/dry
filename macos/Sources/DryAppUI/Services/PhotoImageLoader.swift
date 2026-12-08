import AppKit
import CoreGraphics
import CryptoKit
import DryCore
import Foundation
import ImageIO
import os
import Photos
import UniformTypeIdentifiers

/// Loads PhotoKit thumbnails and canvas images as Sendable CGImages with a warm RAM + disk thumbnail cache.
@MainActor
public final class PhotoImageLoader {
    public static let appThumbnailLongEdge = 640
    public static let gridThumbnailLongEdge = 360
    private static let maxThumbnailCount = 900
    private static let maxFullResCount = 20

    private var thumbnailCache: [String: CGImage] = [:]
    private var thumbnailOrder: [String] = []
    private var fullResCache: [String: CGImage] = [:]
    private var fullResOrder: [String] = []

    private let diskCacheDirectory: URL?
    private let cachingManager = PHCachingImageManager()
    private var assetByID: [String: PHAsset] = [:]
    private var warmedAssetIDs = Set<String>()
    private var inFlightLoads: [String: Task<CGImage?, Never>] = [:]

    public static func defaultDiskCacheDirectory() -> URL? {
        let isXCTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        if isXCTest {
            return nil
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Dry/thumbs", isDirectory: true)
    }

    public init(diskCacheDirectory: URL? = PhotoImageLoader.defaultDiskCacheDirectory()) {
        self.diskCacheDirectory = diskCacheDirectory
    }

    public func cachedImage(localIdentifier: String, targetLongEdge: Int) -> CGImage? {
        if targetLongEdge <= 960 {
            return thumbnailCache[cacheKey(id: localIdentifier, longEdge: targetLongEdge)]
        }
        return fullResCache[cacheKey(id: localIdentifier, longEdge: targetLongEdge)]
    }

    public func cachedCroppedImage(
        localIdentifier: String,
        crop: NormalizedRect,
        targetLongEdge: Int = PhotoImageLoader.gridThumbnailLongEdge
    ) -> CGImage? {
        let key = croppedCacheKey(id: localIdentifier, crop: crop, longEdge: targetLongEdge)
        return thumbnailCache[key]
    }

    public func warmAssets(for localIdentifiers: [String]) {
        let missing = localIdentifiers.filter {
            !$0.isEmpty && !warmedAssetIDs.contains($0) && assetByID[$0] == nil
        }
        guard !missing.isEmpty else { return }

        var uniqueMissing: [String] = []
        uniqueMissing.reserveCapacity(missing.count)
        var seen = Set<String>()
        for id in missing where !id.isEmpty && seen.insert(id).inserted {
            uniqueMissing.append(id)
        }
        guard !uniqueMissing.isEmpty else { return }

        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.version = .current

        let warmSize = CGSize(
            width: CGFloat(Self.gridThumbnailLongEdge),
            height: CGFloat(Self.gridThumbnailLongEdge)
        )

        var start = 0
        let batchSize = 120
        while start < uniqueMissing.count {
            let end = min(start + batchSize, uniqueMissing.count)
            let chunk = Array(uniqueMissing[start..<end])
            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: nil)
            var fetched: [PHAsset] = []
            fetched.reserveCapacity(fetchResult.count)
            fetchResult.enumerateObjects { asset, _, _ in
                self.assetByID[asset.localIdentifier] = asset
                self.warmedAssetIDs.insert(asset.localIdentifier)
                fetched.append(asset)
            }
            for id in chunk {
                warmedAssetIDs.insert(id)
            }
            if !fetched.isEmpty {
                cachingManager.startCachingImages(
                    for: fetched,
                    targetSize: warmSize,
                    contentMode: .aspectFit,
                    options: options
                )
            }
            start = end
        }
    }

    public func prefetchThumbnails(
        localIdentifiers: [String],
        targetLongEdge: Int = PhotoImageLoader.appThumbnailLongEdge,
        allowNetworkAccess: Bool = true
    ) {
        warmAssets(for: localIdentifiers)
        let missing = localIdentifiers.filter {
            cachedImage(localIdentifier: $0, targetLongEdge: targetLongEdge) == nil
        }
        guard !missing.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for id in missing {
                if Task.isCancelled { break }
                _ = await self.loadImage(
                    localIdentifier: id,
                    targetLongEdge: targetLongEdge,
                    allowNetworkAccess: allowNetworkAccess
                )
            }
        }
    }

    public func loadImage(
        localIdentifier: String,
        targetLongEdge: Int,
        allowNetworkAccess: Bool = true
    ) async -> CGImage? {
        let key = cacheKey(id: localIdentifier, longEdge: targetLongEdge)
        let isThumbnail = targetLongEdge <= 960

        if isThumbnail, let hit = thumbnailCache[key] {
            return hit
        }
        if !isThumbnail, let hit = fullResCache[key] {
            return hit
        }

        if let existingTask = inFlightLoads[key] {
            return await existingTask.value
        }

        let diskURL = isThumbnail ? Self.diskCacheURL(forKey: key, in: diskCacheDirectory) : nil
        let task = Task<CGImage?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            if let diskURL {
                let decodedFromDisk = await Task.detached(priority: .userInitiated) {
                    Self.loadDiskJPEG(at: diskURL)
                }.value
                if let decodedFromDisk {
                    return decodedFromDisk
                }
            }

            let preloadedAsset = self.assetByID[localIdentifier]
            guard let cgImage = await self.fetchCGImage(
                asset: preloadedAsset,
                localIdentifier: localIdentifier,
                targetLongEdge: targetLongEdge,
                allowNetworkAccess: allowNetworkAccess
            ) else {
                return nil
            }

            if let diskURL {
                Task.detached(priority: .utility) {
                    Self.writeDiskJPEG(cgImage, to: diskURL)
                }
            }
            return cgImage
        }

        inFlightLoads[key] = task
        let result = await task.value
        inFlightLoads.removeValue(forKey: key)

        if let result {
            store(result, forKey: key, isThumbnail: isThumbnail)
        }
        return result
    }

    public func loadCroppedThumbnail(
        localIdentifier: String,
        crop: NormalizedRect,
        targetLongEdge: Int = PhotoImageLoader.gridThumbnailLongEdge,
        allowNetworkAccess: Bool = true
    ) async -> CGImage? {
        let croppedKey = croppedCacheKey(id: localIdentifier, crop: crop, longEdge: targetLongEdge)
        if let hit = thumbnailCache[croppedKey] {
            return hit
        }
        if let existingTask = inFlightLoads[croppedKey] {
            return await existingTask.value
        }

        let diskURL = Self.diskCacheURL(forKey: croppedKey, in: diskCacheDirectory)
        let task = Task<CGImage?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            if let diskURL {
                let decodedFromDisk = await Task.detached(priority: .userInitiated) {
                    Self.loadDiskJPEG(at: diskURL)
                }.value
                if let decodedFromDisk {
                    return decodedFromDisk
                }
            }

            guard let baseImage = await self.loadImage(
                localIdentifier: localIdentifier,
                targetLongEdge: targetLongEdge,
                allowNetworkAccess: allowNetworkAccess
            ) else {
                return nil
            }

            let croppedImage = await Task.detached(priority: .userInitiated) {
                let cropped = Self.cropImage(baseImage, normalizedCrop: crop)
                if let diskURL {
                    Self.writeDiskJPEG(cropped, to: diskURL)
                }
                return cropped
            }.value
            return croppedImage
        }

        inFlightLoads[croppedKey] = task
        let result = await task.value
        inFlightLoads.removeValue(forKey: croppedKey)

        if let result {
            store(result, forKey: croppedKey, isThumbnail: true)
        }
        return result
    }

    public func loadFullResolutionCGImage(
        localIdentifier: String,
        allowNetworkAccess: Bool = true
    ) async -> CGImage? {
        await Self.fetchFullResolutionCGImage(
            localIdentifier: localIdentifier,
            allowNetworkAccess: allowNetworkAccess
        )
    }

    public func clearCache() {
        thumbnailCache.removeAll()
        thumbnailOrder.removeAll()
        fullResCache.removeAll()
        fullResOrder.removeAll()
        assetByID.removeAll()
        warmedAssetIDs.removeAll()
        for task in inFlightLoads.values {
            task.cancel()
        }
        inFlightLoads.removeAll()
        cachingManager.stopCachingImagesForAllAssets()
    }

    private func cacheKey(id: String, longEdge: Int) -> String {
        "\(id)#\(longEdge)"
    }

    private func croppedCacheKey(id: String, crop: NormalizedRect, longEdge: Int) -> String {
        let qx = Int((crop.x * 10_000.0).rounded())
        let qy = Int((crop.y * 10_000.0).rounded())
        let qw = Int((crop.width * 10_000.0).rounded())
        let qh = Int((crop.height * 10_000.0).rounded())
        return "\(id)#\(longEdge)#c\(qx),\(qy),\(qw),\(qh)"
    }

    nonisolated private static func diskCacheURL(forKey key: String, in directory: URL?) -> URL? {
        guard let directory else { return nil }
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(hex).jpg")
    }

    nonisolated private static func loadDiskJPEG(at url: URL) -> CGImage? {
        guard FileManager.default.fileExists(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
    }

    nonisolated private static func writeDiskJPEG(_ image: CGImage, to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.86
        ]
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        try? (data as Data).write(to: url, options: .atomic)
    }

    nonisolated private static func cropImage(_ image: CGImage, normalizedCrop: NormalizedRect) -> CGImage {
        let crop = normalizedCrop.clamped()
        let rect = CGRect(
            x: crop.x * Double(image.width),
            y: crop.y * Double(image.height),
            width: max(crop.width * Double(image.width), 1.0),
            height: max(crop.height * Double(image.height), 1.0)
        ).integral
        return image.cropping(to: rect) ?? image
    }

    private func store(_ image: CGImage, forKey key: String, isThumbnail: Bool) {
        if isThumbnail {
            if thumbnailCache[key] == nil {
                thumbnailOrder.append(key)
            }
            thumbnailCache[key] = image
            while thumbnailOrder.count > Self.maxThumbnailCount {
                let evicted = thumbnailOrder.removeFirst()
                thumbnailCache.removeValue(forKey: evicted)
            }
        } else {
            if fullResCache[key] == nil {
                fullResOrder.append(key)
            }
            fullResCache[key] = image
            while fullResOrder.count > Self.maxFullResCount {
                let evicted = fullResOrder.removeFirst()
                fullResCache.removeValue(forKey: evicted)
            }
        }
    }

    private func fetchCGImage(
        asset preloadedAsset: PHAsset?,
        localIdentifier: String,
        targetLongEdge: Int,
        allowNetworkAccess: Bool
    ) async -> CGImage? {
        let asset: PHAsset
        if let preloadedAsset {
            asset = preloadedAsset
        } else {
            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
            guard let fetched = fetchResult.firstObject else { return nil }
            assetByID[localIdentifier] = fetched
            warmedAssetIDs.insert(localIdentifier)
            asset = fetched
        }

        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = allowNetworkAccess
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.version = .current

        let size = CGSize(width: CGFloat(targetLongEdge), height: CGFloat(targetLongEdge))
        let resumed = OSAllocatedUnfairLock(initialState: false)

        return await withCheckedContinuation { (continuation: CheckedContinuation<CGImage?, Never>) in
            cachingManager.requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                let shouldResume = resumed.withLock { alreadyResumed -> Bool in
                    if alreadyResumed { return false }
                    alreadyResumed = true
                    return true
                }
                guard shouldResume else { return }

                let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                continuation.resume(returning: cgImage)
            }
        }
    }

    private static func fetchFullResolutionCGImage(
        localIdentifier: String,
        allowNetworkAccess: Bool
    ) async -> CGImage? {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }

        let fallbackMax = max(asset.pixelWidth, asset.pixelHeight)
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = allowNetworkAccess
        options.deliveryMode = .highQualityFormat
        options.version = .current

        let resumed = OSAllocatedUnfairLock(initialState: false)
        let imageData = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, _ in
                let shouldResume = resumed.withLock { alreadyResumed -> Bool in
                    if alreadyResumed { return false }
                    alreadyResumed = true
                    return true
                }
                guard shouldResume else { return }
                continuation.resume(returning: data)
            }
        }

        guard let data = imageData,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawW = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let rawH = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let maxEdge = max(max(rawW, rawH), max(fallbackMax, 1))

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
            return oriented
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
