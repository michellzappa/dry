import Foundation

/// Single row exported into indesign-merge.csv.
public struct PrintMergeRow: Equatable, Sendable {
    public let sequence: Int
    public let slug: String
    public let capturedDate: String
    public let buurt: String
    public let wijk: String
    public let stadsdeel: String
    public let bikeBrand: String
    public let bagOrigin: String
    public let bagType: String
    public let bagColor: String
    public let integrity: String
    public let bikeState: String
    public let saddleFacing: String
    public let cameraProfile: String
    public let imageRelativePath: String

    public init(
        sequence: Int,
        slug: String,
        capturedDate: String,
        buurt: String,
        wijk: String,
        stadsdeel: String,
        bikeBrand: String,
        bagOrigin: String,
        bagType: String,
        bagColor: String,
        integrity: String,
        bikeState: String = "Unknown",
        saddleFacing: String = "Unknown",
        cameraProfile: String,
        imageRelativePath: String
    ) {
        self.sequence = sequence
        self.slug = slug
        self.capturedDate = capturedDate
        self.buurt = buurt
        self.wijk = wijk
        self.stadsdeel = stadsdeel
        self.bikeBrand = bikeBrand
        self.bagOrigin = bagOrigin
        self.bagType = bagType
        self.bagColor = bagColor
        self.integrity = integrity
        self.bikeState = bikeState
        self.saddleFacing = saddleFacing
        self.cameraProfile = cameraProfile
        self.imageRelativePath = imageRelativePath
    }
}

/// Quality warning raised when a print plate falls below resolution floor or clips bleed.
public struct PrintPlateWarning: Equatable, Sendable {
    public let sequence: Int
    public let slug: String
    public let effectiveLongEdgePx: Int
    public let floorPx: Int
    public let belowResolutionFloor: Bool
    public let bleedClipped: Bool

    public init(
        sequence: Int,
        slug: String,
        effectiveLongEdgePx: Int,
        floorPx: Int,
        belowResolutionFloor: Bool,
        bleedClipped: Bool
    ) {
        self.sequence = sequence
        self.slug = slug
        self.effectiveLongEdgePx = effectiveLongEdgePx
        self.floorPx = floorPx
        self.belowResolutionFloor = belowResolutionFloor
        self.bleedClipped = bleedClipped
    }
}

/// Metadata summary written to print-report.txt.
public struct PrintExportSummary: Equatable, Sendable {
    public let exportedAt: Date
    public let presetName: String
    public let plateCount: Int
    public let bleedMm: Double
    public let dpi: Int
    public let colorSpace: ExportColorSpace
    public let format: ExportImageFormat
    public let warnings: [PrintPlateWarning]

    public init(
        exportedAt: Date,
        presetName: String,
        plateCount: Int,
        bleedMm: Double,
        dpi: Int,
        colorSpace: ExportColorSpace,
        format: ExportImageFormat,
        warnings: [PrintPlateWarning]
    ) {
        self.exportedAt = exportedAt
        self.presetName = presetName
        self.plateCount = plateCount
        self.bleedMm = bleedMm
        self.dpi = dpi
        self.colorSpace = colorSpace
        self.format = format
        self.warnings = warnings
    }
}

/// Deterministic filename, InDesign Data Merge CSV, and preflight report builder.
public enum PrintPackFormatter {
    public static func sanitizeToken(_ value: String?) -> String {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "unknown"
        }
        let folded = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()

        var out = ""
        var lastWasDash = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.lowercaseLetters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash && !out.isEmpty {
                out.append("-")
                lastWasDash = true
            }
        }
        while out.hasSuffix("-") {
            out.removeLast()
        }
        return out.isEmpty ? "unknown" : out
    }

    public static func plateFilename(
        sequence: Int,
        bikeBrand: String?,
        bagOrigin: String?,
        buurtName: String?,
        format: ExportImageFormat
    ) -> String {
        let indexStr = String(format: "%03d", max(sequence, 1))
        let bike = sanitizeToken(bikeBrand)
        let bag = sanitizeToken(bagOrigin)
        let buurt = sanitizeToken(buurtName)
        let ext = format == .tiff ? "tif" : "jpg"
        return "\(indexStr)_\(bike)_\(bag)_\(buurt).\(ext)"
    }

    public static func encodeInDesignCSV(rows: [PrintMergeRow]) -> String {
        var lines: [String] = [
            "sequence,slug,capturedDate,buurt,wijk,stadsdeel,bikeBrand,bagOrigin,bagType,bagColor,integrity,bikeState,saddleFacing,cameraProfile,@image"
        ]

        for row in rows {
            let fields = [
                String(format: "%03d", row.sequence),
                row.slug,
                row.capturedDate,
                row.buurt,
                row.wijk,
                row.stadsdeel,
                row.bikeBrand,
                row.bagOrigin,
                row.bagType,
                row.bagColor,
                row.integrity,
                row.bikeState,
                row.saddleFacing,
                row.cameraProfile,
                row.imageRelativePath
            ].map(escapeCSVField)
            lines.append(fields.joined(separator: ","))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    public static func formatPrintReport(_ summary: PrintExportSummary) -> String {
        let iso = ISO8601DateFormatter()
        var lines: [String] = [
            "Dry Print Pack Preflight Report",
            "Exported: \(iso.string(from: summary.exportedAt))",
            "Preset: \(summary.presetName)",
            "Plates: \(summary.plateCount)",
            String(format: "Bleed: %.1f mm @ %d DPI (%@, %@)", summary.bleedMm, summary.dpi, summary.colorSpace.rawValue, summary.format.rawValue),
            ""
        ]

        if summary.warnings.isEmpty {
            lines.append("Warnings: 0")
        } else {
            lines.append("Warnings (\(summary.warnings.count)):")
            for warning in summary.warnings {
                var flags: [String] = []
                if warning.belowResolutionFloor {
                    flags.append("below-floor(\(warning.effectiveLongEdgePx)px<\(warning.floorPx)px)")
                }
                if warning.bleedClipped {
                    flags.append("bleed-clipped")
                }
                let seq = String(format: "%03d", warning.sequence)
                lines.append("  \(seq) \(warning.slug): \(flags.joined(separator: ", "))")
            }
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func escapeCSVField(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return field
    }
}
