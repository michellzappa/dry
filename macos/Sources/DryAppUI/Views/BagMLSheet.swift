import AppKit
import CoreGraphics
import DryCore
import SwiftUI

private enum BagMLReviewFilter: String, CaseIterable, Sendable {
    case topGuesses
    case needsLabel
    case ocrHits

    var displayLabel: String {
        switch self {
        case .topGuesses: return "Top Guesses"
        case .needsLabel: return "Needs Label"
        case .ocrHits: return "OCR Hits"
        }
    }
}

/// Interactive on-device Bag ML training, batch scan, active-learning, and Create ML export studio.
public struct BagMLSheet: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    public let onOpenInTriage: (Specimen) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var reviewFilter: BagMLReviewFilter = .topGuesses
    @State private var isExportingDataset: Bool = false
    @State private var exportMessage: String?

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        onOpenInTriage: @escaping (Specimen) -> Void
    ) {
        self.service = service
        self.specimens = specimens
        self.onOpenInTriage = onOpenInTriage
    }

    private var brandOptions: [TaxonomyOption] {
        service.taxonomy.mergedOptions(
            base: service.taxonomy.bagOrigin,
            customValues: service.customValues(for: \.bagOrigin)
        )
    }

    private var nonMissingSpecimens: [Specimen] {
        specimens.filter { !($0.heroCapture?.missingFromPhotos ?? true) }
    }

    private var untaggedSpecimens: [Specimen] {
        nonMissingSpecimens.filter {
            ($0.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var filteredRows: [Specimen] {
        switch reviewFilter {
        case .topGuesses:
            return untaggedSpecimens
                .filter { !(service.bagMLPredictions[$0.id]?.topCandidates.isEmpty ?? true) }
                .sorted { lhs, rhs in
                    let lc = service.bagMLPredictions[lhs.id]?.topCandidates.first?.confidence ?? 0
                    let rc = service.bagMLPredictions[rhs.id]?.topCandidates.first?.confidence ?? 0
                    return lc == rc ? lhs.capturedAt > rhs.capturedAt : lc > rc
                }
        case .needsLabel:
            return untaggedSpecimens.sorted { lhs, rhs in
                let lc = service.bagMLPredictions[lhs.id]?.topCandidates.first?.confidence ?? -1
                let rc = service.bagMLPredictions[rhs.id]?.topCandidates.first?.confidence ?? -1
                return lc == rc ? lhs.capturedAt < rhs.capturedAt : lc < rc
            }
        case .ocrHits:
            return untaggedSpecimens
                .filter { !(service.bagMLPredictions[$0.id]?.matchedOCRTokens.isEmpty ?? true) }
                .sorted { $0.capturedAt > $1.capturedAt }
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerSummaryBar
            Divider()

            brandCountsBar
            Divider()

            controlsBar
            Divider()

            if filteredRows.isEmpty {
                ContentUnavailableView(
                    emptyTitle,
                    systemImage: "cpu",
                    description: Text(emptyDescription)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredRows.prefix(120)) { specimen in
                            BagMLReviewRow(
                                specimen: specimen,
                                prediction: service.bagMLPredictions[specimen.id],
                                taxonomy: service.taxonomy,
                                brandOptions: brandOptions,
                                imageLoader: service.imageLoader,
                                allowNetworkDownload: service.allowNetworkDownload,
                                onConfirm: { label in
                                    service.acceptBagMLOrigin(label, for: specimen)
                                },
                                onOpenInTriage: {
                                    dismiss()
                                    onOpenInTriage(specimen)
                                }
                            )
                        }
                    }
                    .padding(14)
                }
            }

            if let exportMessage {
                Divider()
                HStack {
                    Text(verbatim: exportMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
        .frame(width: 780, height: 640)
    }

    private var emptyTitle: String {
        switch reviewFilter {
        case .topGuesses: return "No ML Guesses Yet"
        case .needsLabel: return "All Sightings Labeled"
        case .ocrHits: return "No OCR Matches Yet"
        }
    }

    private var emptyDescription: String {
        switch reviewFilter {
        case .topGuesses:
            return "Click Scan All to analyze saddle images with Vision, and tag a couple of bags per brand."
        case .needsLabel:
            return "Every non-missing Specimen already has a Bag Origin label."
        case .ocrHits:
            return "Run Scan All to extract Dutch retail logos and text from cropped plates."
        }
    }

    private var headerSummaryBar: some View {
        let eval = service.bagMLEvaluation
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Bag Brand ML (On-Device Vision)")
                    .font(.headline)
                HStack(spacing: 10) {
                    Text(verbatim: "Trained on \(eval.labeledCount) bikes (\(eval.distinctBrands) brands)")
                    Text(verbatim: "Scanned \(service.bagMLCachedCount)/\(nonMissingSpecimens.count)")
                    if let acc = eval.leaveOneOutAccuracy {
                        let pct = Int((acc * 100.0).rounded())
                        Text(verbatim: "LOO Accuracy: \(pct)% (\(eval.leaveOneOutCorrectCount)/\(eval.leaveOneOutEvaluatedCount))")
                            .foregroundStyle(.green)
                    } else {
                        Text("LOO Accuracy: tag 2+ bikes per brand")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            Spacer()

            if service.isScanningBagML {
                ProgressView(
                    value: Double(service.bagMLProgressCompleted),
                    total: Double(max(service.bagMLProgressTotal, 1))
                )
                .frame(width: 110)

                Text(verbatim: "\(service.bagMLProgressCompleted)/\(service.bagMLProgressTotal)")
                    .font(.caption.monospacedDigit())
                    .fixedSize()

                Button("Stop") {
                    service.cancelBagMLScan()
                }
                .fixedSize()
            } else {
                Button("Scan All") {
                    service.scanAllForBagML()
                }
                .buttonStyle(.borderedProminent)
                .fixedSize()
            }

            Button("Export CreateML...") {
                exportCreateMLFolder()
            }
            .disabled(isExportingDataset || eval.labeledCount == 0)
            .fixedSize()

            Button("Done") {
                dismiss()
            }
            .fixedSize()
        }
        .padding(14)
    }

    @ViewBuilder
    private var brandCountsBar: some View {
        let counts = service.bagMLEvaluation.countsByBrand.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }
        if counts.isEmpty {
            HStack {
                Text("No labeled bags yet. Tag a few examples per brand in Triage or below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(counts, id: \.key) { item in
                        let label = service.taxonomy.label(for: item.key, in: service.taxonomy.bagOrigin) ?? item.key
                        Text(verbatim: "\(label): \(item.value)")
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 12) {
            Picker(selection: $reviewFilter) {
                ForEach(BagMLReviewFilter.allCases, id: \.self) { filter in
                    Text(filter.displayLabel).tag(filter)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Spacer()

            Text(verbatim: "\(filteredRows.count) untagged shown")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func exportCreateMLFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export CreateML Folders"
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        isExportingDataset = true
        exportMessage = "Exporting labeled crops for Create ML..."
        Task {
            do {
                let count = try await service.exportCreateMLDataset(to: dest)
                exportMessage = "Exported \(count) labeled 4:5 bag crops to \(dest.path)."
            } catch {
                exportMessage = error.localizedDescription
            }
            isExportingDataset = false
        }
    }
}

private struct BagMLReviewRow: View {
    let specimen: Specimen
    let prediction: BagMLPrediction?
    let taxonomy: TaxonomyCatalog
    let brandOptions: [TaxonomyOption]
    let imageLoader: PhotoImageLoader
    let allowNetworkDownload: Bool
    let onConfirm: (String) -> Void
    let onOpenInTriage: () -> Void

    @State private var thumb: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            Color.black.opacity(0.08)
                .frame(width: 64, height: 80)
                .overlay {
                    if let thumb {
                        Image(decorative: thumb, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .rotationEffect(.degrees(specimen.rotationDegrees))
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: specimen.slug ?? specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption.weight(.semibold))
                    Text(verbatim: specimen.displayNeighborhood)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let prediction, let top = prediction.topCandidates.first {
                    let topLabel = taxonomy.label(for: top.label, in: taxonomy.bagOrigin) ?? top.label
                    let pct = Int((top.confidence * 100.0).rounded())
                    HStack(spacing: 8) {
                        Text(verbatim: "Top guess: \(topLabel) (\(pct)% · \(top.source.displayLabel))")
                            .font(.subheadline.weight(.medium))
                        if !prediction.matchedOCRTokens.isEmpty {
                            Text(verbatim: "OCR: \(prediction.matchedOCRTokens.joined(separator: ", "))")
                                .font(.caption2.monospaced())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                } else {
                    Text("No visual or OCR match yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let top = prediction?.topCandidates.first {
                let topLabel = taxonomy.label(for: top.label, in: taxonomy.bagOrigin) ?? top.label
                Button("Confirm \(topLabel)") {
                    onConfirm(top.label)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
            }

            Menu("Teach Brand") {
                ForEach(brandOptions) { option in
                    Button(option.label) {
                        onConfirm(option.id)
                    }
                }
            }
            .controlSize(.small)
            .fixedSize()

            Button("Triage") {
                onOpenInTriage()
            }
            .controlSize(.small)
            .fixedSize()
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .task(id: specimen.id) {
            guard let heroID = specimen.heroCapture?.localIdentifier else { return }
            guard let loaded = await imageLoader.loadImage(
                localIdentifier: heroID,
                targetLongEdge: 320,
                allowNetworkAccess: allowNetworkDownload
            ) else {
                return
            }
            let crop = specimen.framing.crop
            let cropRect = CGRect(
                x: crop.x * Double(loaded.width),
                y: crop.y * Double(loaded.height),
                width: max(crop.width * Double(loaded.width), 1),
                height: max(crop.height * Double(loaded.height), 1)
            ).integral
            thumb = loaded.cropping(to: cropRect) ?? loaded
        }
    }
}
