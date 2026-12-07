import AppKit
import DryCore
import SwiftData
import SwiftUI

/// Sheet for exporting Web Archive Bundles and Print / Zine Packs.
public struct ExportSheet: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ExportPreset.name, order: .forward) private var presets: [ExportPreset]

    @State private var target: ExportTarget = .web
    @State private var selectedPresetId: UUID?

    @State private var gpsPolicy: GPSPolicy = .coarsen150m
    @State private var printFormat: ExportImageFormat = .tiff
    @State private var printColorSpace: ExportColorSpace = .displayP3
    @State private var printBleedMm: Double = 3.0
    @State private var printDpi: Int = 300
    @State private var printLongEdgePx: Int = 0
    @State private var printTrimShortEdgeMm: Double = 148.0

    @State private var outputFolderPath: String = ""
    @State private var isExporting: Bool = false
    @State private var progressCompleted: Int = 0
    @State private var progressTotal: Int = 0
    @State private var currentSlug: String = ""
    @State private var errorMessage: String?
    @State private var resultSummary: String?
    @State private var exportedArtifactURL: URL?

    public init(service: PhotoIngestionService, specimens: [Specimen]) {
        self.service = service
        self.specimens = specimens
    }

    private var curatedSpecimens: [Specimen] {
        specimens.filter { $0.status != .archived }
    }

    private var missingHeroCount: Int {
        curatedSpecimens.filter(\.hasMissingHero).count
    }

    private var belowFloorCount: Int {
        curatedSpecimens.filter {
            $0.resolutionAssessment(floorPx: service.resolutionFloorPx)?.belowResolutionFloor ?? false
        }.count
    }

    private var filteredPresets: [ExportPreset] {
        presets.filter { $0.target == target }
    }

    public var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Export Target") {
                    Picker("Target", selection: $target) {
                        Text("Web Archive Bundle").tag(ExportTarget.web)
                        Text("Print / Zine Pack").tag(ExportTarget.print)
                    }
                    .pickerStyle(.segmented)

                    if !filteredPresets.isEmpty {
                        Picker("Preset", selection: $selectedPresetId) {
                            ForEach(filteredPresets) { preset in
                                Text(preset.name).tag(Optional(preset.id))
                            }
                        }
                    }
                }

                Section("Options") {
                    if target == .web {
                        Picker("Public GPS Policy", selection: $gpsPolicy) {
                            ForEach(GPSPolicy.allCases, id: \.self) { policy in
                                Text(policy.displayLabel).tag(policy)
                            }
                        }
                    } else {
                        Picker("Image Format", selection: $printFormat) {
                            Text("TIFF (LZW)").tag(ExportImageFormat.tiff)
                            Text("JPEG (Max Quality)").tag(ExportImageFormat.jpeg)
                        }

                        Picker("Color Space", selection: $printColorSpace) {
                            Text("Display P3").tag(ExportColorSpace.displayP3)
                            Text("sRGB").tag(ExportColorSpace.srgb)
                        }

                        HStack {
                            Text("Bleed (mm)")
                            Spacer()
                            TextField("3.0", value: $printBleedMm, format: .number)
                                .frame(width: 80)
                                .multilineTextAlignment(.trailing)
                        }

                        HStack {
                            Text("DPI")
                            Spacer()
                            TextField("300", value: $printDpi, format: .number)
                                .frame(width: 80)
                                .multilineTextAlignment(.trailing)
                        }

                        HStack {
                            Text("Trim Short Edge (mm)")
                            Spacer()
                            TextField("148", value: $printTrimShortEdgeMm, format: .number)
                                .frame(width: 80)
                                .multilineTextAlignment(.trailing)
                        }
                    }

                    HStack {
                        TextField("Output Folder", text: $outputFolderPath)
                            .font(.caption.monospaced())
                        Button("Choose...") {
                            pickFolder()
                        }
                    }
                }

                Section("Preflight Summary") {
                    LabeledContent("Live Specimens", value: "\(curatedSpecimens.count)")
                    LabeledContent("Missing Hero Assets", value: "\(missingHeroCount)")
                    LabeledContent("Below Resolution Floor", value: "\(belowFloorCount)")
                }

                if isExporting {
                    Section("Progress") {
                        ProgressView(
                            value: Double(progressCompleted),
                            total: Double(max(progressTotal, 1))
                        )
                        Text(verbatim: "Rendering \(currentSlug) (\(progressCompleted)/\(progressTotal))")
                            .font(.caption.monospaced())
                    }
                }

                if let resultSummary {
                    Section("Export Complete") {
                        Text(verbatim: resultSummary)
                            .font(.callout)
                            .foregroundStyle(.green)
                        if let url = exportedArtifactURL {
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section("Error") {
                        Text(verbatim: errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button("Close") {
                    dismiss()
                }
                .disabled(isExporting)

                Spacer()

                Button("Export") {
                    Task {
                        await runExport()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting || curatedSpecimens.isEmpty || outputFolderPath.isEmpty)
            }
            .padding(14)
        }
        .frame(width: 540, height: 560)
        .onAppear {
            applyDefaultsForTarget()
        }
        .onChange(of: target) { _, _ in
            applyDefaultsForTarget()
        }
        .onChange(of: selectedPresetId) { _, newID in
            if let preset = presets.first(where: { $0.id == newID }) {
                applyPreset(preset)
            }
        }
    }

    private func applyDefaultsForTarget() {
        let exportsRoot = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Dev/dry/exports", isDirectory: true)

        if target == .web {
            outputFolderPath = exportsRoot.appendingPathComponent("web-bundle").path
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd"
            let stamp = formatter.string(from: Date())
            outputFolderPath = exportsRoot.appendingPathComponent("print-pack-\(stamp)").path
        }

        if let first = filteredPresets.first {
            selectedPresetId = first.id
            applyPreset(first)
        }
    }

    private func applyPreset(_ preset: ExportPreset) {
        gpsPolicy = preset.gpsPolicy
        printFormat = preset.format
        printColorSpace = preset.colorSpace
        printBleedMm = preset.bleedMm
        printDpi = preset.dpi
        printLongEdgePx = preset.longEdgePx
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            outputFolderPath = url.path
        }
    }

    private func runExport() async {
        isExporting = true
        errorMessage = nil
        resultSummary = nil
        exportedArtifactURL = nil
        defer { isExporting = false }

        let destURL = URL(fileURLWithPath: outputFolderPath, isDirectory: true)
        let mlContext = service.makeWebPlateMLContext(specimens: specimens)

        do {
            if target == .web {
                let exporter = WebBundleExporter()
                let result = try await exporter.export(
                    specimens: specimens,
                    taxonomy: service.taxonomy,
                    geoResolver: service.geoResolver,
                    imageLoader: service.imageLoader,
                    destinationDirectory: destURL,
                    gpsPolicy: gpsPolicy,
                    resolutionFloorPx: service.resolutionFloorPx,
                    allowNetworkDownload: service.allowNetworkDownload,
                    mlContext: mlContext
                ) { progress in
                    progressCompleted = progress.completed
                    progressTotal = progress.total
                    currentSlug = progress.currentSlug
                }
                service.saveAndBackup()
                exportedArtifactURL = result.manifestURL
                resultSummary = "Exported \(result.exportedCount) specimens to \(result.manifestURL.lastPathComponent) (skipped missing: \(result.skippedMissingCount), below floor: \(result.belowFloorCount))."
            } else {
                let exporter = PrintPackExporter()
                let presetName = presets.first(where: { $0.id == selectedPresetId })?.name ?? "Custom Print"
                let result = try await exporter.export(
                    specimens: specimens,
                    presetName: presetName,
                    bleedMm: printBleedMm,
                    dpi: printDpi,
                    colorSpace: printColorSpace,
                    format: printFormat,
                    longEdgePx: printLongEdgePx,
                    taxonomy: service.taxonomy,
                    imageLoader: service.imageLoader,
                    destinationDirectory: destURL,
                    trimShortEdgeMm: printTrimShortEdgeMm,
                    resolutionFloorPx: service.resolutionFloorPx,
                    allowNetworkDownload: service.allowNetworkDownload,
                    mlContext: mlContext
                ) { progress in
                    progressCompleted = progress.completed
                    progressTotal = progress.total
                    currentSlug = progress.currentSlug
                }
                service.saveAndBackup()
                exportedArtifactURL = result.csvURL
                resultSummary = "Exported \(result.summary.plateCount) plates with \(result.summary.warnings.count) warnings (skipped missing: \(result.skippedMissingCount))."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
