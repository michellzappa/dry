import DryCore
import Foundation
import os
import Photos

/// Result of reading EXIF and image headers for one PhotoKit asset.
public struct ExifExtractionOutcome: Sendable {
    public let status: ExifStatus
    public let exif: ExtractedExif?
    public let inCloud: Bool
    public let errorMessage: String?

    public init(
        status: ExifStatus,
        exif: ExtractedExif?,
        inCloud: Bool,
        errorMessage: String?
    ) {
        self.status = status
        self.exif = exif
        self.inCloud = inCloud
        self.errorMessage = errorMessage
    }
}

private struct RawImageFetchResult: Sendable {
    let data: Data?
    let inCloud: Bool
    let cancelled: Bool
    let errorMessage: String?
}

/// Fetches raw image data from PhotoKit and parses EXIF headers off the main actor.
public enum ExifExtractor {
    public static func extract(
        localIdentifier: String,
        fallbackPixelWidth: Int,
        fallbackPixelHeight: Int,
        allowNetworkAccess: Bool
    ) async -> ExifExtractionOutcome {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetchResult.firstObject else {
            return ExifExtractionOutcome(
                status: .failed,
                exif: nil,
                inCloud: false,
                errorMessage: "Asset not found in Photos library"
            )
        }

        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = allowNetworkAccess
        options.version = .current
        options.deliveryMode = .highQualityFormat

        let resumed = OSAllocatedUnfairLock(initialState: false)
        let rawResult = await withCheckedContinuation { (continuation: CheckedContinuation<RawImageFetchResult, Never>) in
            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                let shouldResume = resumed.withLock { alreadyResumed -> Bool in
                    if alreadyResumed { return false }
                    alreadyResumed = true
                    return true
                }
                guard shouldResume else { return }

                let inCloud = (info?[PHImageResultIsInCloudKey] as? NSNumber)?.boolValue ?? false
                let cancelled = (info?[PHImageCancelledKey] as? NSNumber)?.boolValue ?? false
                let nsError = info?[PHImageErrorKey] as? NSError

                continuation.resume(
                    returning: RawImageFetchResult(
                        data: data,
                        inCloud: inCloud,
                        cancelled: cancelled,
                        errorMessage: nsError?.localizedDescription
                    )
                )
            }
        }

        if let data = rawResult.data,
           let parsed = ExifParser.parse(
               imageData: data,
               fallbackPixelWidth: fallbackPixelWidth,
               fallbackPixelHeight: fallbackPixelHeight
           ) {
            return ExifExtractionOutcome(
                status: .extracted,
                exif: parsed,
                inCloud: rawResult.inCloud,
                errorMessage: nil
            )
        }

        if rawResult.cancelled {
            return ExifExtractionOutcome(
                status: .pending,
                exif: nil,
                inCloud: rawResult.inCloud,
                errorMessage: "Request cancelled"
            )
        }

        if rawResult.inCloud && !allowNetworkAccess {
            return ExifExtractionOutcome(
                status: .pending,
                exif: nil,
                inCloud: true,
                errorMessage: "Asset is in iCloud and network download is disabled"
            )
        }

        return ExifExtractionOutcome(
            status: .failed,
            exif: nil,
            inCloud: rawResult.inCloud,
            errorMessage: rawResult.errorMessage ?? "Failed to read image header"
        )
    }
}
