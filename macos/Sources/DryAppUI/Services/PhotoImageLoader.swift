import AppKit
import CoreGraphics
import Foundation
import os
import Photos

/// Loads PhotoKit thumbnails and full-resolution canvas images as Sendable CGImages.
@MainActor
public final class PhotoImageLoader {
    private static let maxThumbnailCount = 200
    private static let maxFullResCount = 20

    private var thumbnailCache: [String: CGImage] = [:]
    private var thumbnailOrder: [String] = []
    private var fullResCache: [String: CGImage] = [:]
    private var fullResOrder: [String] = []

    public init() {}

    public func cachedImage(localIdentifier: String, targetLongEdge: Int) -> CGImage? {
        if targetLongEdge <= 600 {
            return thumbnailCache[cacheKey(id: localIdentifier, longEdge: targetLongEdge)]
        }
        return fullResCache[cacheKey(id: localIdentifier, longEdge: targetLongEdge)]
    }

    public func loadImage(
        localIdentifier: String,
        targetLongEdge: Int,
        allowNetworkAccess: Bool = true
    ) async -> CGImage? {
        let key = cacheKey(id: localIdentifier, longEdge: targetLongEdge)
        let isThumbnail = targetLongEdge <= 600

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
}
