import AppKit
import CoreGraphics
import DryCore
import SwiftUI

/// Reusable menu item helpers shared by Catalog quick-correct menus.
@MainActor
enum CentaurTaxonomyMenus {
    static let quickOriginIDs: Set<String> = ["unbranded", "other"]

    static func prioritizedOrigins(from options: [TaxonomyOption]) -> (
        quick: [TaxonomyOption],
        remaining: [TaxonomyOption]
    ) {
        let quick = options.filter { quickOriginIDs.contains($0.id.lowercased()) }
        let remaining = options.filter { !quickOriginIDs.contains($0.id.lowercased()) }
        return (quick, remaining)
    }

    @ViewBuilder
    static func originMenuItems(
        options: [TaxonomyOption],
        onSelect: @escaping (String?) -> Void
    ) -> some View {
        let grouped = prioritizedOrigins(from: options)
        ForEach(grouped.quick) { option in
            Button(option.label) {
                onSelect(option.id)
            }
        }
        if !grouped.quick.isEmpty && !grouped.remaining.isEmpty {
            Divider()
        }
        ForEach(grouped.remaining) { option in
            Button(option.label) {
                onSelect(option.id)
            }
        }
        Divider()
        Button("Clear Bag Origin") {
            onSelect(nil)
        }
    }

    @ViewBuilder
    static func taxonomyMenuItems(
        options: [TaxonomyOption],
        clearTitle: String,
        onSelect: @escaping (String?) -> Void
    ) -> some View {
        ForEach(options) { option in
            Button(option.label) {
                onSelect(option.id)
            }
        }
        Divider()
        Button(clearTitle) {
            onSelect(nil)
        }
    }
}

/// Focused on-device Vision model studio: scan status, training distribution, auto-accept, and duplicate merge.
public struct BagMLSheet: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    public let onFilterOrigin: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var isExportingDataset: Bool = false
    @State private var exportMessage: String?
    @State private var isConfirmingAutoAccept: Bool = false

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        onFilterOrigin: @escaping (String) -> Void
    ) {
        self.service = service
        self.specimens = specimens
        self.onFilterOrigin = onFilterOrigin
    }

    private var nonMissingSpecimens: [Specimen] {
        specimens.filter { !($0.heroCapture?.missingFromPhotos ?? true) }
    }

    private var autoAcceptPlan: [BagMLAutoAcceptCandidate] {
        service.bagMLAutoAcceptPlan()
    }

    private var autoAcceptBreakdown: String {
        var counts: [String: Int] = [:]
        for candidate in autoAcceptPlan {
            counts[candidate.label, default: 0] += 1
        }
        return counts
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { "\(service.taxonomy.label(for: $0.key, in: service.taxonomy.bagOrigin) ?? $0.key): \($0.value)" }
            .joined(separator: ", ")
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSummaryBar
            Divider()

            trainingDistributionSection
            Divider()

            autoAcceptSection
            Divider()

            duplicatesSection

            if let exportMessage {
                Divider()
                HStack {
                    Text(verbatim: exportMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .frame(minWidth: 640, idealWidth: 700, minHeight: 460, idealHeight: 540)
    }

    private var headerSummaryBar: some View {
        let eval = service.bagMLEvaluation
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Model (On-Device Vision)")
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
                .frame(width: 100)

                Text(verbatim: "\(service.bagMLProgressCompleted)/\(service.bagMLProgressTotal)")
                    .font(.caption.monospacedDigit())
                    .fixedSize()

                Button("Stop") {
                    service.cancelBagMLScan()
                }
                .fixedSize()
            } else {
                Button("Scan Unscanned") {
                    service.scanAllForBagML(publishOnCompletion: true)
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
        .padding(16)
    }

    private var trainingDistributionSection: some View {
        let eval = service.bagMLEvaluation
        let counts = eval.countsByBrand.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }
        let hasSkew = eval.labeledCount > 0 && (eval.distinctBrands < 3 || counts.contains(where: { $0.value < 3 }))

        return VStack(alignment: .leading, spacing: 8) {
            Text("Training Distribution")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if counts.isEmpty {
                Text("No hand-labeled bags yet. Tag a few examples per brand in Catalog to train the classifier.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(counts, id: \.key) { item in
                            let label = service.taxonomy.label(for: item.key, in: service.taxonomy.bagOrigin) ?? item.key
                            Button {
                                onFilterOrigin(item.key)
                                dismiss()
                            } label: {
                                Text(verbatim: "\(label): \(item.value)")
                                    .font(.caption.monospacedDigit())
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color.secondary.opacity(0.16), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .fixedSize()
                            .help("Filter Catalog to \(label)")
                        }
                    }
                }

                if hasSkew {
                    Text("Tag 3 to 5 examples per common brand before bulk confirming so one brand does not dominate guesses.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var autoAcceptSection: some View {
        let threshold = service.bagMLAutoAcceptThreshold
        let calibration = service.bagMLEvaluation.calibration(atThreshold: threshold)
        let planCount = autoAcceptPlan.count

        return VStack(alignment: .leading, spacing: 8) {
            Text("Auto-Accept Confident Guesses")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Text("Threshold")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Picker(selection: $service.bagMLAutoAcceptThreshold) {
                    ForEach([0.80, 0.85, 0.90, 0.95], id: \.self) { value in
                        Text(verbatim: "\(Int((value * 100).rounded()))%").tag(value)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .fixedSize()

                if let precision = calibration.precision {
                    Text(verbatim: "Right \(Int((precision * 100).rounded()))% of the time (\(calibration.correctCount)/\(calibration.sampleCount) tagged)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(precision >= 0.95 ? .green : .orange)
                        .fixedSize()
                        .help("Leave-one-out check on hand-labeled bikes at or above this threshold.")
                } else {
                    Text("Not enough tagged bikes to check this level")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                Spacer()

                if !service.lastAutoAcceptBatch.isEmpty {
                    Button("Undo \(service.lastAutoAcceptBatch.count)") {
                        service.undoLastAutoAccept()
                    }
                    .fixedSize()
                }

                Button("Accept \(planCount)") {
                    isConfirmingAutoAccept = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(planCount == 0 || service.isScanningBagML)
                .fixedSize()
                .help("Set the top guess on untagged bikes at or above this confidence.")
                .confirmationDialog(
                    "Accept \(planCount) guesses?",
                    isPresented: $isConfirmingAutoAccept
                ) {
                    Button("Accept \(planCount)") {
                        service.autoAcceptBagMLOrigins()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(verbatim: "\(autoAcceptBreakdown). They stay out of training until confirmed, and Undo restores all of them.")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var duplicatesSection: some View {
        let byID = Dictionary(specimens.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: "Suspected Duplicates (\(service.duplicateSuspects.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if service.duplicateSuspects.isEmpty {
                Text("No suspected duplicates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(service.duplicateSuspects) { pair in
                            if let first = byID[pair.firstID], let second = byID[pair.secondID] {
                                BagMLDuplicateRow(
                                    pair: pair,
                                    first: first,
                                    second: second,
                                    imageLoader: service.imageLoader,
                                    allowNetworkDownload: service.allowNetworkDownload,
                                    onMerge: {
                                        service.mergeDuplicatePair(pair)
                                    },
                                    onKeepBoth: {
                                        service.dismissDuplicatePair(pair)
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

private struct BagMLDuplicateRow: View {
    let pair: BagMLDuplicatePair
    let first: Specimen
    let second: Specimen
    let imageLoader: PhotoImageLoader
    let allowNetworkDownload: Bool
    let onMerge: () -> Void
    let onKeepBoth: () -> Void

    @State private var firstThumb: CGImage?
    @State private var secondThumb: CGImage?

    var body: some View {
        let simPct = Int((pair.similarity * 100.0).rounded())
        let distText = pair.distanceMeters.map { "\(Int($0.rounded()))m apart" } ?? "no GPS"
        let minutes = Int((pair.timeDeltaSeconds / 60.0).rounded())
        let timeText = minutes < 60 ? "\(minutes)m apart" : "\(minutes / 60)h apart"

        return HStack(spacing: 12) {
            duplicateThumb(thumb: firstThumb, rotation: first.rotationDegrees)
            duplicateThumb(thumb: secondThumb, rotation: second.rotationDegrees)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "Similarity \(simPct)% · \(distText) · \(timeText)")
                    .font(.subheadline.weight(.medium))
                Text(verbatim: "\(first.displayNeighborhood) (\(first.capturedAt.formatted(date: .abbreviated, time: .shortened)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: "\(second.displayNeighborhood) (\(second.capturedAt.formatted(date: .abbreviated, time: .shortened)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Keep Both") {
                onKeepBoth()
            }
            .controlSize(.small)
            .fixedSize()

            Button("Merge") {
                onMerge()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .fixedSize()
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .task(id: pair.id) {
            firstThumb = await loadCroppedThumb(for: first)
            secondThumb = await loadCroppedThumb(for: second)
        }
    }

    private func duplicateThumb(thumb: CGImage?, rotation: Double) -> some View {
        Color.black.opacity(0.08)
            .frame(width: 64, height: 80)
            .overlay {
                if let thumb {
                    Image(decorative: thumb, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .rotationEffect(.degrees(rotation))
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func loadCroppedThumb(for specimen: Specimen) async -> CGImage? {
        guard let heroID = specimen.heroCapture?.localIdentifier,
              let loaded = await imageLoader.loadImage(
                  localIdentifier: heroID,
                  targetLongEdge: 320,
                  allowNetworkAccess: allowNetworkDownload
              ) else {
            return nil
        }
        let crop = specimen.framing.crop
        let cropRect = CGRect(
            x: crop.x * Double(loaded.width),
            y: crop.y * Double(loaded.height),
            width: max(crop.width * Double(loaded.width), 1),
            height: max(crop.height * Double(loaded.height), 1)
        ).integral
        return loaded.cropping(to: cropRect) ?? loaded
    }
}
