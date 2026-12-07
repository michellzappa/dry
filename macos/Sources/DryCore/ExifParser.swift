import Foundation
import ImageIO

/// Pure ImageIO header parser and camera profile classifier.
public enum ExifParser {
    /// Returns pixel dimensions after applying EXIF orientation tags 5 through 8.
    public static func orientedDimensions(
        rawWidth: Int,
        rawHeight: Int,
        orientation: Int
    ) -> (width: Int, height: Int) {
        if (5...8).contains(orientation) {
            return (rawHeight, rawWidth)
        }
        return (rawWidth, rawHeight)
    }

    /// Maps extracted camera model, focal length, and digital zoom into a CameraProfile.
    public static func classifyProfile(
        cameraModel: String?,
        focalLength35mm: Int?,
        digitalZoomRatio: Double?
    ) -> CameraProfile {
        let normalizedModel = (cameraModel ?? "").lowercased()

        if normalizedModel.contains("15 pro"), let focalLength35mm, focalLength35mm >= 110 {
            return .iphone15Pro5x
        }

        if normalizedModel.contains("air") {
            let hasDigitalZoom = (digitalZoomRatio ?? 1.0) >= 1.8
            let hasZoomFocal = (focalLength35mm ?? 0) >= 45
            if hasDigitalZoom || hasZoomFocal {
                return .iphoneAir2x
            }
        }

        return .other
    }

    /// Parses image headers from raw file bytes without decoding full pixels.
    public static func parse(
        imageData: Data,
        fallbackPixelWidth: Int,
        fallbackPixelHeight: Int
    ) -> ExtractedExif? {
        guard
            let source = CGImageSourceCreateWithData(imageData as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return nil
        }

        return parse(
            properties: properties,
            fallbackPixelWidth: fallbackPixelWidth,
            fallbackPixelHeight: fallbackPixelHeight
        )
    }

    /// Parses an ImageIO property dictionary using NSNumber bridging for numeric keys.
    public static func parse(
        properties: [CFString: Any],
        fallbackPixelWidth: Int,
        fallbackPixelHeight: Int
    ) -> ExtractedExif {
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]

        let tiffMake = tiff?[kCGImagePropertyTIFFMake] as? String
        let cameraModel = tiff?[kCGImagePropertyTIFFModel] as? String
        let lensMake = exif?[kCGImagePropertyExifLensMake] as? String
        let lensModel = exif?[kCGImagePropertyExifLensModel] as? String

        let focalLengthMm = (exif?[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue
        let focalLength35mm = (exif?[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.intValue
        let digitalZoomRatio = (exif?[kCGImagePropertyExifDigitalZoomRatio] as? NSNumber)?.doubleValue
        let exposureTime = (exif?[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue
        let fNumber = (exif?[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue
        let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue
        let colorProfileName = properties[kCGImagePropertyProfileName] as? String

        let rawOrientation =
            (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ??
            (tiff?[kCGImagePropertyTIFFOrientation] as? NSNumber)?.intValue ??
            1
        let orientation = (1...8).contains(rawOrientation) ? rawOrientation : 1

        let propWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let propHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let oriented: (width: Int, height: Int)
        if propWidth > 0 && propHeight > 0 {
            oriented = orientedDimensions(
                rawWidth: propWidth,
                rawHeight: propHeight,
                orientation: orientation
            )
        } else {
            // PHAsset.pixelWidth/pixelHeight are already oriented on macOS.
            oriented = (fallbackPixelWidth, fallbackPixelHeight)
        }

        let profile = classifyProfile(
            cameraModel: cameraModel,
            focalLength35mm: focalLength35mm,
            digitalZoomRatio: digitalZoomRatio
        )

        return ExtractedExif(
            tiffMake: tiffMake,
            cameraModel: cameraModel,
            lensMake: lensMake,
            lensModel: lensModel,
            focalLengthMm: focalLengthMm,
            focalLength35mm: focalLength35mm,
            digitalZoomRatio: digitalZoomRatio,
            exposureTime: exposureTime,
            fNumber: fNumber,
            iso: iso,
            colorProfileName: colorProfileName,
            exifOrientation: orientation,
            orientedPixelWidth: oriented.width,
            orientedPixelHeight: oriented.height,
            profile: profile
        )
    }
}
