import AppKit
import CoreGraphics
import Foundation
import ImageIO
import os
import Photos

/// Loads PhotoKit thumbnails and canvas images as Sendable CGImages with a warm LRU thumbnail cache.
@MainActor
public final class PhotoImageLoader {
    public static let appThumbnailLongEdge = 640
    private static let maxThumbnailCount = 650
    private static let maxFullResCount = 20

    private var thumbnailCache: [String: CGImage] = [:]
    private var thumbnailOrder: [String] = []
    private var fullResCache: [String: CGImage] = [:]
    private var fullResOrder: [String] = []

    public init() {}

    public func cachedImage(localIdentifier: String, targetLongEdge: Int) -> CGImage? {
        if targetLongEdge <= 960 {
            return thumbnailCache[cacheKey(id: localIdentifier, longEdge: targetLongEdge)]
        }
        return fullResCache[cacheKey(id: localIdentifier, longEdge: targetLongEdge)]
    }

    public func prefetchThumbnails(
        localIdentifiers: [String],
        targetLongEdge: Int = PhotoImageLoader.appThumbnailLongEdge,
        allowNetworkAccess: Bool = true
    ) {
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

        guard let cgImage = await Self.fetchCGImage(
            localIdentifier: localIdentifier,
            targetLongEdge: targetLongEdge,
            allowNetworkAccess: allowNetworkAccess
        ) else {
            return nil
        }

        store(cgImage, forKey: key, isThumbnail: isThumbnail)
        return cgImage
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
    }

    private func cacheKey(id: String, longEdge: Int) -> String {
        "\(id)#\(longEdge)"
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

    private static func fetchCGImage(
        localIdentifier: String,
        targetLongEdge: Int,
        allowNetworkAccess: Bool
    ) async -> CGImage? {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }

        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = allowNetworkAccess
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.version = .current

        let size = CGSize(width: CGFloat(targetLongEdge), height: CGFloat(targetLongEdge))
        let resumed = OSAllocatedUnfairLock(initialState: false)

        return await withCheckedContinuation { (continuation: CheckedContinuation<CGImage?, Never>) in
            PHImageManager.default().requestImage(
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
