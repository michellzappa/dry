import CoreGraphics
import DryCore
import Foundation
import os
import Vision

/// Errors raised during on-device Vision feature extraction or Create ML dataset export.
public enum OnDeviceBagMLError: Error, LocalizedError {
    case missingFeaturePrint
    case unsupportedFeatureElementType
    case failedToRenderCrop

    public var errorDescription: String? {
        switch self {
        case .missingFeaturePrint:
            return "Vision did not return an image feature print."
        case .unsupportedFeatureElementType:
            return "Unsupported Vision feature print element type."
        case .failedToRenderCrop:
            return "Could not crop image for on-device Bag ML."
        }
    }
}

/// On-device Apple Vision feature extractor (FeaturePrint + HSV saddle color + Dutch/English OCR) with binary plist cache.
public final class OnDeviceBagMLService: Sendable {
    private struct CacheFile: Codable {
        let version: Int
        let records: [BagMLFeatureRecord]
    }

    public let cacheURL: URL
    private let cacheLock: OSAllocatedUnfairLock<[UUID: BagMLFeatureRecord]>

    public init(cacheURL: URL? = nil) {
        self.cacheURL = cacheURL ?? Self.defaultCacheURL()
        self.cacheLock = OSAllocatedUnfairLock(initialState: [:])
    }

    public static func defaultCacheURL() -> URL {
        DryModelContainer.appSupportDirectory().appendingPathComponent("bag-ml-cache.plist")
    }

    public func loadCache() -> [UUID: BagMLFeatureRecord] {
        guard let data = try? Data(contentsOf: cacheURL) else {
            return cacheLock.withLock { $0 }
        }
        let decoder = PropertyListDecoder()
        if let decoded = try? decoder.decode(CacheFile.self, from: data) {
            let map = Dictionary(
                decoded.records.map { ($0.specimenID, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            cacheLock.withLock { $0 = map }
            return map
        }
        return cacheLock.withLock { $0 }
    }

    public func saveCache() throws {
        let records = cacheLock.withLock { Array($0.values) }
        let folder = cacheURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(CacheFile(version: 1, records: records))
        try data.write(to: cacheURL, options: .atomic)
    }

    public func cachedRecord(for specimenID: UUID, matchingFingerprint fingerprint: String? = nil) -> BagMLFeatureRecord? {
        cacheLock.withLock { dict in
            guard let record = dict[specimenID] else { return nil }
            if let fingerprint, record.imageFingerprint != fingerprint {
                return nil
            }
            return record
        }
    }

    public func allCachedRecords() -> [UUID: BagMLFeatureRecord] {
        cacheLock.withLock { $0 }
    }

    public func store(_ record: BagMLFeatureRecord) {
        cacheLock.withLock { $0[record.specimenID] = record }
    }

    public func extractFeatures(
        from sourceImage: CGImage,
        framing: FramingState,
        specimenID: UUID,
        imageFingerprint: String
    ) async throws -> BagMLFeatureRecord {
        let lockedFraming = FramingState(
            crop: framing.crop.enforcingAspectRatio(
                .fourByFive,
                imageWidth: Double(max(sourceImage.width, 1)),
                imageHeight: Double(max(sourceImage.height, 1))
            ),
            rotationDegrees: framing.rotationDegrees,
            aspectRatio: .fourByFive
        )

        return try await Task.detached(priority: .userInitiated) {
            let cropped = try CropRenderer.renderCroppedCGImage(
                sourceImage: sourceImage,
                framing: lockedFraming,
                maxLongEdgePx: 1024,
                colorSpace: .srgb
            )

            let saddleRegion = Self.centeredSubImage(of: cropped, widthFraction: 0.60, heightFraction: 0.55) ?? cropped
            let colorRegion = Self.centeredSubImage(of: cropped, widthFraction: 0.45, heightFraction: 0.40) ?? cropped

            let featureRequest = VNGenerateImageFeaturePrintRequest()
            featureRequest.imageCropAndScaleOption = .scaleFill
            let saddleHandler = VNImageRequestHandler(cgImage: saddleRegion, options: [:])
            try saddleHandler.perform([featureRequest])

            guard let observation = featureRequest.results?.first as? VNFeaturePrintObservation else {
                throw OnDeviceBagMLError.missingFeaturePrint
            }
            let rawFloats = try Self.extractFloats(from: observation)
            let featureVector = BagMLClassifier.l2Normalize(rawFloats)

            let colorHistogram = Self.computeColorHistogram(from: colorRegion)

            let textRequest = VNRecognizeTextRequest()
            textRequest.recognitionLevel = .accurate
            textRequest.recognitionLanguages = ["nl-NL", "en-US"]
            textRequest.usesLanguageCorrection = false

            let fullFeatureRequest = VNGenerateImageFeaturePrintRequest()
            fullFeatureRequest.imageCropAndScaleOption = .scaleFit

            let saliencyRequest = VNGenerateAttentionBasedSaliencyImageRequest()

            let fullHandler = VNImageRequestHandler(cgImage: cropped, options: [:])
            try fullHandler.perform([textRequest, fullFeatureRequest, saliencyRequest])

            let fullFeatureVector: [Float]
            if let fullObservation = fullFeatureRequest.results?.first as? VNFeaturePrintObservation {
                let rawFullFloats = try Self.extractFloats(from: fullObservation)
                fullFeatureVector = BagMLClassifier.l2Normalize(rawFullFloats)
            } else {
                fullFeatureVector = []
            }

            let subjectFrameCoverage = Self.computeSubjectFrameCoverage(
                from: saliencyRequest.results?.first as? VNSaliencyImageObservation
            )
            let facingDescriptor = Self.computeFacingDescriptor(from: cropped)

            let ocrTokens = (textRequest.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            return BagMLFeatureRecord(
                specimenID: specimenID,
                imageFingerprint: imageFingerprint,
                featureVector: featureVector,
                fullFeatureVector: fullFeatureVector,
                colorHistogram: colorHistogram,
                ocrTokens: ocrTokens,
                subjectFrameCoverage: subjectFrameCoverage,
                facingDescriptor: facingDescriptor,
                extractedAt: Date()
            )
        }.value
    }

    /// Computes a non-flip-invariant 4x4 spatial gradient-orientation descriptor (64 L2-normalized floats)
    /// over the full 4:5 frame so left-facing vs. right-facing bikes and saddles produce mirror-opposite vectors.
    public static func computeFacingDescriptor(from cgImage: CGImage) -> [Float] {
        let width = 48
        let height = 60
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return Array(repeating: 0, count: 64)
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let rawPtr = ctx.data else {
            return Array(repeating: 0, count: 64)
        }

        let pixels = rawPtr.bindMemory(to: UInt8.self, capacity: width * height)
        var bins = [Float](repeating: 0, count: 64)

        for y in 1..<(height - 1) {
            let cellRow = min(3, (y * 4) / height)
            let rowAbove = (y - 1) * width
            let rowCurr = y * width
            let rowBelow = (y + 1) * width
            for x in 1..<(width - 1) {
                let tl = Double(pixels[rowAbove + x - 1])
                let tc = Double(pixels[rowAbove + x])
                let tr = Double(pixels[rowAbove + x + 1])
                let ml = Double(pixels[rowCurr + x - 1])
                let mr = Double(pixels[rowCurr + x + 1])
                let bl = Double(pixels[rowBelow + x - 1])
                let bc = Double(pixels[rowBelow + x])
                let br = Double(pixels[rowBelow + x + 1])

                let gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)
                let gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)
                let mag = hypot(gx, gy)
                if mag < 12.0 { continue }

                // Map gradient angle into [0, pi) across 4 orientation bins (0, 45, 90, 135 deg).
                var angle = atan2(gy, gx)
                if angle < 0 { angle += .pi }
                let shifted = (angle + (.pi / 8.0)).truncatingRemainder(dividingBy: .pi)
                let oriBin = min(3, max(0, Int((shifted / .pi) * 4.0)))
                let cellCol = min(3, (x * 4) / width)
                bins[(cellRow * 4 + cellCol) * 4 + oriBin] += Float(mag)
            }
        }

        return BagMLClassifier.l2Normalize(bins)
    }

    /// Computes a normalized 24-bin HSV descriptor (16 hue + 8 neutral luminance bins).
    public static func computeColorHistogram(from cgImage: CGImage) -> [Float] {
        let size = 64
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return Array(repeating: 0, count: 24)
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        guard let rawPtr = ctx.data else {
            return Array(repeating: 0, count: 24)
        }

        let bytes = rawPtr.bindMemory(to: UInt8.self, capacity: size * size * 4)
        var bins = [Float](repeating: 0, count: 24)

        for idx in 0..<(size * size) {
            let base = idx * 4
            let r = Double(bytes[base]) / 255.0
            let g = Double(bytes[base + 1]) / 255.0
            let b = Double(bytes[base + 2]) / 255.0

            let maxV = max(r, max(g, b))
            let minV = min(r, min(g, b))
            let delta = maxV - minV
            let sat = maxV > 1e-6 ? (delta / maxV) : 0.0

            if sat >= 0.18 && maxV >= 0.15 && delta > 1e-6 {
                var hue: Double
                if maxV == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                } else if maxV == g {
                    hue = ((b - r) / delta) + 2.0
                } else {
                    hue = ((r - g) / delta) + 4.0
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
                let hueBin = min(max(Int(hue * 16.0), 0), 15)
                bins[hueBin] += 1.0
            } else {
                let lumBin = 16 + min(max(Int(maxV * 8.0), 0), 7)
                bins[lumBin] += 1.0
            }
        }

        return BagMLClassifier.l2Normalize(bins)
    }

    /// Suggests a 4:5 portrait crop centered on Vision attention saliency, or nil if no salient region is detected.
    public static func suggestSaliencyCrop(for cgImage: CGImage) -> DryCore.NormalizedRect? {
        let imgW = Double(cgImage.width)
        let imgH = Double(cgImage.height)
        guard imgW > 1, imgH > 1 else { return nil }

        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let observation = request.results?.first,
              let salient = observation.salientObjects,
              !salient.isEmpty else {
            return nil
        }

        var unionRect = salient[0].boundingBox
        for obj in salient.dropFirst() {
            unionRect = unionRect.union(obj.boundingBox)
        }
        guard unionRect.width > 0.01, unionRect.height > 0.01 else {
            return nil
        }

        // Convert Vision bottom-left origin (y up) to top-left normalized coordinates.
        let tlCenterX = unionRect.midX
        let tlCenterY = 1.0 - unionRect.midY
        let targetW = min(max(Double(unionRect.width) * 2.1, 0.52), 1.0)
        let targetH = min(max(Double(unionRect.height) * 2.2, 0.68), 1.0)
        let originX = min(max(tlCenterX - targetW * 0.5, 0.0), 1.0 - targetW)
        let originY = min(max(tlCenterY - targetH * 0.5, 0.0), 1.0 - targetH)

        let raw = DryCore.NormalizedRect(x: originX, y: originY, width: targetW, height: targetH)
        return raw.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
    }

    @MainActor
    public func exportCreateMLDataset(
        specimens: [Specimen],
        imageLoader: PhotoImageLoader,
        destinationFolder: URL,
        allowNetworkDownload: Bool,
        onProgress: (@MainActor (Int, Int) -> Void)? = nil
    ) async throws -> Int {
        let labeled = specimens.filter {
            guard let origin = $0.bagOrigin?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !origin.isEmpty,
                  let hero = $0.heroCapture,
                  !hero.missingFromPhotos else {
                return false
            }
            return true
        }

        try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        var exportedCount = 0

        for (index, specimen) in labeled.enumerated() {
            onProgress?(index, labeled.count)
            guard let originRaw = specimen.bagOrigin,
                  let hero = specimen.heroCapture else {
                continue
            }

            let sanitizedFolder = Self.sanitizeFolderToken(originRaw)
            let labelDir = destinationFolder.appendingPathComponent(sanitizedFolder, isDirectory: true)
            try FileManager.default.createDirectory(at: labelDir, withIntermediateDirectories: true)

            guard let sourceImage = await imageLoader.loadImage(
                localIdentifier: hero.localIdentifier,
                targetLongEdge: 1024,
                allowNetworkAccess: allowNetworkDownload
            ) else {
                continue
            }

            let lockedCrop = specimen.framing.crop.enforcingAspectRatio(
                .fourByFive,
                imageWidth: Double(max(sourceImage.width, 1)),
                imageHeight: Double(max(sourceImage.height, 1))
            )
            let lockedFraming = FramingState(
                crop: lockedCrop,
                rotationDegrees: specimen.rotationDegrees,
                aspectRatio: .fourByFive
            )

            let rendered = try await Task.detached(priority: .userInitiated) {
                try CropRenderer.render(
                    sourceImage: sourceImage,
                    request: CropRenderRequest(
                        framing: lockedFraming,
                        maxLongEdgePx: 1024,
                        colorSpace: .srgb,
                        format: .jpeg,
                        jpegQuality: 0.90,
                        dpi: 72
                    )
                )
            }.value

            let filenameBase = specimen.slug ?? specimen.id.uuidString
            let outURL = labelDir.appendingPathComponent("\(filenameBase).jpg")
            try rendered.data.write(to: outURL, options: .atomic)
            exportedCount += 1
        }

        onProgress?(labeled.count, labeled.count)
        return exportedCount
    }

    private static func centeredSubImage(
        of image: CGImage,
        widthFraction: Double,
        heightFraction: Double
    ) -> CGImage? {
        let w = Double(image.width)
        let h = Double(image.height)
        let cropW = max((w * widthFraction).rounded(), 1)
        let cropH = max((h * heightFraction).rounded(), 1)
        let rect = CGRect(
            x: max(((w - cropW) * 0.5).rounded(), 0),
            y: max(((h - cropH) * 0.5).rounded(), 0),
            width: min(cropW, w),
            height: min(cropH, h)
        ).integral
        return image.cropping(to: rect)
    }

    private static func extractFloats(from observation: VNFeaturePrintObservation) throws -> [Float] {
        let data = observation.data
        switch observation.elementType {
        case .float:
            let count = min(observation.elementCount, data.count / MemoryLayout<Float>.stride)
            return data.withUnsafeBytes { buf in
                (0..<count).map { idx in
                    buf.loadUnaligned(fromByteOffset: idx * MemoryLayout<Float>.stride, as: Float.self)
                }
            }
        case .double:
            let count = min(observation.elementCount, data.count / MemoryLayout<Double>.stride)
            return data.withUnsafeBytes { buf in
                (0..<count).map { idx in
                    Float(buf.loadUnaligned(fromByteOffset: idx * MemoryLayout<Double>.stride, as: Double.self))
                }
            }
        default:
            throw OnDeviceBagMLError.unsupportedFeatureElementType
        }
    }

    /// Measures how much of the 4:5 frame the primary salient subject (bag/saddle) occupies (0...1).
    private static func computeSubjectFrameCoverage(from observation: VNSaliencyImageObservation?) -> Double? {
        guard let observation else { return nil }
        if let objects = observation.salientObjects, !objects.isEmpty {
            let center = CGPoint(x: 0.5, y: 0.5)
            // Prefer the largest salient box containing or closest to the frame center.
            let ranked = objects.sorted { lhs, rhs in
                let lhsContains = lhs.boundingBox.contains(center)
                let rhsContains = rhs.boundingBox.contains(center)
                if lhsContains != rhsContains { return lhsContains }
                return (lhs.boundingBox.width * lhs.boundingBox.height) > (rhs.boundingBox.width * rhs.boundingBox.height)
            }
            if let primary = ranked.first {
                let area = Double(primary.boundingBox.width * primary.boundingBox.height)
                let clamped = min(max(area, 0.01), 1.0)
                return (clamped * 10_000).rounded() / 10_000
            }
        }

        // Fallback: fraction of saliency heatmap pixels above 0.5 intensity.
        let buffer = observation.pixelBuffer
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 0, height > 0 else { return nil }

        var activeCount = 0
        for y in 0..<height {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: Float32.self)
            for x in 0..<width where row[x] >= 0.5 {
                activeCount += 1
            }
        }
        let ratio = Double(activeCount) / Double(width * height)
        let clamped = min(max(ratio, 0.01), 1.0)
        return (clamped * 10_000).rounded() / 10_000
    }

    private static func sanitizeFolderToken(_ raw: String) -> String {
        let lower = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let replaced = lower.replacingOccurrences(of: "[^a-z0-9-]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return replaced.isEmpty ? "other" : replaced
    }
}
