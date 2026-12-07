import AppKit
import CoreGraphics
import DryCore
import SwiftUI

private enum BagMLReviewFilter: String, CaseIterable, Sendable {
    case topGuesses
    case needsLabel
    case ocrHits
    case autoAccepted
    case duplicates

    var displayLabel: String {
        switch self {
        case .topGuesses: return "Top Guesses"
        case .needsLabel: return "Needs Label"
        case .ocrHits: return "OCR Hits"
        case .autoAccepted: return "Auto-Accepted"
        case .duplicates: return "Duplicates"
        }
    }
}

private struct BagMLZoomSelection: Identifiable, Equatable {
    let id: UUID
}

enum BagMLZoomMode: String, CaseIterable, Sendable {
    case saddleCrop
    case fullPhoto

    var displayLabel: String {
        switch self {
        case .saddleCrop: return "Saddle Crop"
        case .fullPhoto: return "Full Photo"
        }
    }
}

/// Reusable menu item helpers shared by Catalog quick-correct menus and Zoom quick-tag controls.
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

/// Interactive on-device Bag ML training, batch scan, active-learning, and Create ML export studio.
public struct BagMLSheet: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    public let onOpenInTriage: (Specimen) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var reviewFilter: BagMLReviewFilter = .topGuesses
    @State private var selectedBrandFilter: String = ""
    @State private var zoomedSelection: BagMLZoomSelection?
    @State private var isExportingDataset: Bool = false
    @State private var exportMessage: String?
    @State private var isConfirmingAutoAccept: Bool = false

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

    private var colorOptions: [TaxonomyOption] {
        service.taxonomy.mergedOptions(
            base: service.taxonomy.bagColor,
            customValues: service.customValues(for: \.bagColor)
        )
    }

    private var bikeBrandOptions: [TaxonomyOption] {
        service.taxonomy.mergedOptions(
            base: service.taxonomy.bikeBrand,
            customValues: service.customValues(for: \.bikeBrand)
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

    private var availableFilterBrands: [String] {
        var ids = Set(service.bagMLEvaluation.countsByBrand.keys)
        for prediction in service.bagMLPredictions.values {
            if let top = prediction.topCandidates.first?.label {
                ids.insert(top)
            }
        }
        return ids.sorted { lhs, rhs in
            let lLabel = service.taxonomy.label(for: lhs, in: service.taxonomy.bagOrigin) ?? lhs
            let rLabel = service.taxonomy.label(for: rhs, in: service.taxonomy.bagOrigin) ?? rhs
            return lLabel.localizedCaseInsensitiveCompare(rLabel) == .orderedAscending
        }
    }

    private var filteredRows: [Specimen] {
        let baseRows: [Specimen]
        switch reviewFilter {
        case .topGuesses:
            baseRows = untaggedSpecimens
                .filter { !(service.bagMLPredictions[$0.id]?.topCandidates.isEmpty ?? true) }
                .sorted { lhs, rhs in
                    let lc = service.bagMLPredictions[lhs.id]?.topCandidates.first?.confidence ?? 0
                    let rc = service.bagMLPredictions[rhs.id]?.topCandidates.first?.confidence ?? 0
                    return lc == rc ? lhs.capturedAt > rhs.capturedAt : lc > rc
                }
        case .needsLabel:
            baseRows = untaggedSpecimens.sorted { lhs, rhs in
                let lc = service.bagMLPredictions[lhs.id]?.topCandidates.first?.confidence ?? -1
                let rc = service.bagMLPredictions[rhs.id]?.topCandidates.first?.confidence ?? -1
                return lc == rc ? lhs.capturedAt < rhs.capturedAt : lc < rc
            }
        case .ocrHits:
            baseRows = untaggedSpecimens
                .filter { !(service.bagMLPredictions[$0.id]?.matchedOCRTokens.isEmpty ?? true) }
                .sorted { $0.capturedAt > $1.capturedAt }
        case .autoAccepted:
            // Lowest confidence first: the ones most worth a look.
            baseRows = nonMissingSpecimens
                .filter { service.autoAcceptedBagOriginIDs.contains($0.id) }
                .sorted { lhs, rhs in
                    let lc = service.bagMLPredictions[lhs.id]?.topCandidates.first?.confidence ?? 0
                    let rc = service.bagMLPredictions[rhs.id]?.topCandidates.first?.confidence ?? 0
                    return lc == rc ? lhs.capturedAt > rhs.capturedAt : lc < rc
                }
        case .duplicates:
            return []
        }

        guard !selectedBrandFilter.isEmpty else { return baseRows }
        return baseRows.filter { specimen in
            let originMatches = specimen.bagOrigin == selectedBrandFilter
            let guessMatches = service.bagMLPredictions[specimen.id]?.topCandidates.first?.label == selectedBrandFilter
            return originMatches || guessMatches
        }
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
        VStack(spacing: 0) {
            headerSummaryBar
            Divider()

            brandCountsBar
            Divider()

            controlsBar
            Divider()

            if reviewFilter == .duplicates {
                if service.duplicateSuspects.isEmpty {
                    ContentUnavailableView(
                        emptyTitle,
                        systemImage: "square.on.square",
                        description: Text(emptyDescription)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let byID = Dictionary(specimens.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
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
                        .padding(14)
                    }
                }
            } else if filteredRows.isEmpty {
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
                                isLiveOnSiteML: service.effectiveTags(for: specimen).bagOriginSource == .model,
                                taxonomy: service.taxonomy,
                                brandOptions: brandOptions,
                                imageLoader: service.imageLoader,
                                allowNetworkDownload: service.allowNetworkDownload,
                                onConfirm: { label in
                                    service.acceptBagMLOrigin(label, for: specimen)
                                },
                                onZoom: {
                                    zoomedSelection = BagMLZoomSelection(id: specimen.id)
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
        .frame(minWidth: 820, idealWidth: 880, minHeight: 640, idealHeight: 680)
        .sheet(item: $zoomedSelection) { selection in
            BagMLZoomSheet(
                service: service,
                specimens: specimens,
                queue: filteredRows,
                brandOptions: brandOptions,
                colorOptions: colorOptions,
                bikeBrandOptions: bikeBrandOptions,
                advanceOnOriginEdit: true,
                initialSpecimenID: selection.id,
                onClose: {
                    zoomedSelection = nil
                },
                onOpenInTriage: { target in
                    zoomedSelection = nil
                    dismiss()
                    onOpenInTriage(target)
                }
            )
        }
    }

    private var emptyTitle: String {
        switch reviewFilter {
        case .topGuesses: return "No ML Guesses Yet"
        case .needsLabel: return "All Sightings Labeled"
        case .ocrHits: return "No OCR Matches Yet"
        case .autoAccepted: return "Nothing Auto-Accepted"
        case .duplicates: return "No Suspected Duplicates"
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
        case .autoAccepted:
            return "Labels accepted in bulk show here until you confirm or change them."
        case .duplicates:
            return "Run Scan All to compare visual similarity and GPS proximity across bikes."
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
                    if !selectedBrandFilter.isEmpty {
                        Button("All Brands") {
                            selectedBrandFilter = ""
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .fixedSize()
                    }
                    ForEach(counts, id: \.key) { item in
                        let label = service.taxonomy.label(for: item.key, in: service.taxonomy.bagOrigin) ?? item.key
                        let isSelected = selectedBrandFilter == item.key
                        Button {
                            selectedBrandFilter = isSelected ? "" : item.key
                        } label: {
                            Text(verbatim: "\(label): \(item.value)")
                                .font(.caption.monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.16),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 10) {
            Picker(selection: $reviewFilter) {
                ForEach(BagMLReviewFilter.allCases, id: \.self) { filter in
                    if filter == .duplicates {
                        Text(verbatim: "Duplicates (\(service.duplicateSuspects.count))").tag(filter)
                    } else {
                        Text(filter.displayLabel).tag(filter)
                    }
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            if reviewFilter != .duplicates && !availableFilterBrands.isEmpty {
                Picker(selection: $selectedBrandFilter) {
                    Text("All Brands").tag("")
                    ForEach(availableFilterBrands, id: \.self) { brand in
                        Text(verbatim: service.taxonomy.label(for: brand, in: service.taxonomy.bagOrigin) ?? brand).tag(brand)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .fixedSize()
            }

            Spacer()

            if reviewFilter != .duplicates {
                autoAcceptControls
            }

            Text(verbatim: reviewFilter == .duplicates ? "\(service.duplicateSuspects.count) pairs" : "\(filteredRows.count) shown")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var autoAcceptControls: some View {
        let threshold = service.bagMLAutoAcceptThreshold
        let calibration = service.bagMLEvaluation.calibration(atThreshold: threshold)
        let planCount = autoAcceptPlan.count
        return HStack(spacing: 8) {
            Text("Accept at")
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
                    .help("Leave-one-out check on bikes you tagged: how often a guess at or above this confidence was right.")
            } else {
                Text("Not enough tagged bikes to check this level")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            Button("Accept \(planCount)") {
                isConfirmingAutoAccept = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(planCount == 0 || service.isScanningBagML)
            .fixedSize()
            .help("Set the top guess on every untagged bike at or above this confidence, when it clearly leads the next brand.")
            .confirmationDialog(
                "Accept \(planCount) guesses?",
                isPresented: $isConfirmingAutoAccept
            ) {
                Button("Accept \(planCount)") {
                    service.autoAcceptBagMLOrigins()
                    reviewFilter = .autoAccepted
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(verbatim: "\(autoAcceptBreakdown). They stay out of training until you confirm them, and Undo puts all of them back.")
            }

            if !service.lastAutoAcceptBatch.isEmpty {
                Button("Undo \(service.lastAutoAcceptBatch.count)") {
                    service.undoLastAutoAccept()
                }
                .fixedSize()
            }
        }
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
    let isLiveOnSiteML: Bool
    let taxonomy: TaxonomyCatalog
    let brandOptions: [TaxonomyOption]
    let imageLoader: PhotoImageLoader
    let allowNetworkDownload: Bool
    let onConfirm: (String) -> Void
    let onZoom: () -> Void
    let onOpenInTriage: () -> Void

    @State private var thumb: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onZoom) {
                Color.black.opacity(0.08)
                    .frame(width: 72, height: 90)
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
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(.black.opacity(0.65), in: Circle())
                            .padding(4)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Zoom Photo")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: specimen.slug ?? specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption.weight(.semibold))
                    Text(verbatim: specimen.displayNeighborhood)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if isLiveOnSiteML {
                        Text("On Site")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.blue.opacity(0.12), in: Capsule())
                            .fixedSize()
                    }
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

            Button {
                onZoom()
            } label: {
                Label("Zoom", systemImage: "magnifyingglass")
            }
            .controlSize(.small)
            .fixedSize()
            .help("Inspect photo up close")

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
                CentaurTaxonomyMenus.originMenuItems(options: brandOptions) { selected in
                    if let selected {
                        onConfirm(selected)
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

struct BagMLZoomSheet: View {
    @Bindable var service: PhotoIngestionService
    let specimens: [Specimen]
    let queue: [Specimen]
    let brandOptions: [TaxonomyOption]
    let colorOptions: [TaxonomyOption]
    let bikeBrandOptions: [TaxonomyOption]
    let advanceOnOriginEdit: Bool
    let onClose: () -> Void
    let onOpenInTriage: (Specimen) -> Void

    @State private var currentSpecimenID: UUID
    @State private var zoomMode: BagMLZoomMode = .saddleCrop
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureStartScale: CGFloat?
    @State private var panOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize?
    @State private var sourceImage: CGImage?
    @State private var croppedImage: CGImage?
    @State private var isLoading: Bool = false

    init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        queue: [Specimen],
        brandOptions: [TaxonomyOption],
        colorOptions: [TaxonomyOption] = [],
        bikeBrandOptions: [TaxonomyOption] = [],
        advanceOnOriginEdit: Bool = true,
        initialSpecimenID: UUID,
        onClose: @escaping () -> Void,
        onOpenInTriage: @escaping (Specimen) -> Void
    ) {
        self.service = service
        self.specimens = specimens
        self.queue = queue
        self.brandOptions = brandOptions
        self.colorOptions = colorOptions
        self.bikeBrandOptions = bikeBrandOptions
        self.advanceOnOriginEdit = advanceOnOriginEdit
        self.onClose = onClose
        self.onOpenInTriage = onOpenInTriage
        _currentSpecimenID = State(initialValue: initialSpecimenID)
    }

    private var currentSpecimen: Specimen? {
        queue.first(where: { $0.id == currentSpecimenID })
            ?? specimens.first(where: { $0.id == currentSpecimenID })
    }

    private var queueIndex: Int? {
        queue.firstIndex(where: { $0.id == currentSpecimenID })
    }

    private var displayedImage: CGImage? {
        switch zoomMode {
        case .saddleCrop:
            return croppedImage ?? sourceImage
        case .fullPhoto:
            return sourceImage
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let specimen = currentSpecimen {
                topBar(for: specimen)
                Divider()
                photoViewport
                Divider()
                bottomBar(for: specimen)
            } else {
                ContentUnavailableView(
                    "Photo Unavailable",
                    systemImage: "photo",
                    description: Text("No photo is currently selected.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 880, idealWidth: 960, minHeight: 680, idealHeight: 740)
        .task(id: currentSpecimenID) {
            await loadHighResImages(for: currentSpecimenID)
        }
    }

    private func topBar(for specimen: Specimen) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: specimen.slug ?? specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                Text(verbatim: specimen.displayNeighborhood)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker(selection: $zoomMode) {
                ForEach(BagMLZoomMode.allCases, id: \.self) { mode in
                    Text(mode.displayLabel).tag(mode)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .onChange(of: zoomMode) { _, _ in
                panOffset = .zero
                dragStartOffset = nil
            }

            HStack(spacing: 6) {
                Button {
                    setZoomScale(max(zoomScale - 0.5, 1.0))
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .disabled(zoomScale <= 1.01)
                .keyboardShortcut("-", modifiers: [])
                .help("Zoom Out (-)")

                Slider(value: $zoomScale, in: 1.0...6.0)
                    .frame(width: 110)

                Button {
                    setZoomScale(min(zoomScale + 0.5, 6.0))
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .disabled(zoomScale >= 5.99)
                .keyboardShortcut("=", modifiers: [])
                .help("Zoom In (=)")

                Text(verbatim: "\(Int((zoomScale * 100.0).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)

                Button("1x") { setZoomScale(1.0) }
                    .controlSize(.small)
                    .fixedSize()
                    .keyboardShortcut("0", modifiers: [])

                Button("2x") { setZoomScale(2.0) }
                    .controlSize(.small)
                    .fixedSize()

                Button("4x") { setZoomScale(4.0) }
                    .controlSize(.small)
                    .fixedSize()
            }

            Button("Close") {
                onClose()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var photoViewport: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            ZStack {
                Color(white: 0.08)

                if let image = displayedImage {
                    let fitted = Self.aspectFitSize(
                        imageWidth: CGFloat(image.width),
                        imageHeight: CGFloat(image.height),
                        in: viewport
                    )
                    let clamped = Self.clampedPan(
                        panOffset,
                        viewport: viewport,
                        fitted: fitted,
                        scale: zoomScale
                    )

                    Image(decorative: image, scale: 1.0)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)
                        .scaleEffect(zoomScale)
                        .offset(clamped)
                } else if isLoading {
                    ProgressView("Loading full resolution...")
                        .tint(.white)
                        .foregroundStyle(.white)
                } else {
                    Text("Could not load photo from Apple Photos.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: viewport.width, height: viewport.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                withAnimation(.easeOut(duration: 0.18)) {
                    if zoomScale > 1.05 {
                        zoomScale = 1.0
                        panOffset = .zero
                        dragStartOffset = nil
                    } else {
                        zoomScale = 2.5
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        guard zoomScale > 1.01, let image = displayedImage else { return }
                        let base = dragStartOffset ?? panOffset
                        if dragStartOffset == nil {
                            dragStartOffset = panOffset
                        }
                        let fitted = Self.aspectFitSize(
                            imageWidth: CGFloat(image.width),
                            imageHeight: CGFloat(image.height),
                            in: viewport
                        )
                        let candidate = CGSize(
                            width: base.width + value.translation.width,
                            height: base.height + value.translation.height
                        )
                        panOffset = Self.clampedPan(
                            candidate,
                            viewport: viewport,
                            fitted: fitted,
                            scale: zoomScale
                        )
                    }
                    .onEnded { _ in
                        dragStartOffset = nil
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = gestureStartScale ?? zoomScale
                        if gestureStartScale == nil {
                            gestureStartScale = zoomScale
                        }
                        let next = min(max(start * value.magnification, 1.0), 6.0)
                        zoomScale = next
                        if next <= 1.01 {
                            panOffset = .zero
                        }
                    }
                    .onEnded { _ in
                        gestureStartScale = nil
                    }
            )
            .onChange(of: zoomScale) { _, newScale in
                if newScale <= 1.01 {
                    panOffset = .zero
                    dragStartOffset = nil
                } else if let image = displayedImage {
                    let fitted = Self.aspectFitSize(
                        imageWidth: CGFloat(image.width),
                        imageHeight: CGFloat(image.height),
                        in: viewport
                    )
                    panOffset = Self.clampedPan(
                        panOffset,
                        viewport: viewport,
                        fitted: fitted,
                        scale: newScale
                    )
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text("Double-click or pinch to zoom · Drag to pan")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
    }

    private func bottomBar(for specimen: Specimen) -> some View {
        let prediction = service.bagMLPredictions[specimen.id]
        let tags = service.effectiveTags(for: specimen)
        let idx = queueIndex
        let prevID: UUID? = idx.flatMap { $0 > 0 ? queue[$0 - 1].id : nil }
        let nextID: UUID? = idx.flatMap { $0 + 1 < queue.count ? queue[$0 + 1].id : nil }

        let originLabel = service.taxonomy.label(for: tags.bagOrigin, in: service.taxonomy.bagOrigin)
            ?? tags.bagOrigin
            ?? "Unset"
        let colorLabel = service.taxonomy.label(for: tags.bagColor, in: service.taxonomy.bagColor)
            ?? tags.bagColor
            ?? "Unset"
        let bikeLabel = service.taxonomy.label(for: tags.bikeBrand, in: service.taxonomy.bikeBrand)
            ?? tags.bikeBrand
            ?? "Unset"

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Button {
                        if let prevID {
                            currentSpecimenID = prevID
                        }
                    } label: {
                        Label("Prev", systemImage: "chevron.left")
                    }
                    .disabled(prevID == nil)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .controlSize(.small)
                    .fixedSize()

                    if let idx {
                        Text(verbatim: "\(idx + 1)/\(queue.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }

                    Button {
                        if let nextID {
                            currentSpecimenID = nextID
                        }
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .disabled(nextID == nil)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .controlSize(.small)
                    .fixedSize()
                }

                Divider()
                    .frame(height: 18)

                if let prediction, let top = prediction.topCandidates.first {
                    let topLabel = service.taxonomy.label(for: top.label, in: service.taxonomy.bagOrigin) ?? top.label
                    let pct = Int((top.confidence * 100.0).rounded())
                    Text(verbatim: "Guess: \(topLabel) (\(pct)% · \(top.source.displayLabel))")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    if !prediction.matchedOCRTokens.isEmpty {
                        Text(verbatim: "OCR: \(prediction.matchedOCRTokens.joined(separator: ", "))")
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                    }
                } else {
                    Text("No visual or OCR match yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if specimen.status == .archived {
                    Text("Excluded")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .fixedSize()
                }
            }

            HStack(spacing: 8) {
                Menu(tags.bagOriginSource == .model ? "Origin: \(originLabel) (ML)" : "Origin: \(originLabel)") {
                    CentaurTaxonomyMenus.originMenuItems(options: brandOptions) { selected in
                        updateBagOrigin(selected, for: specimen)
                    }
                }
                .controlSize(.small)
                .fixedSize()

                Menu(tags.bagColorSource == .model ? "Color: \(colorLabel) (ML)" : "Color: \(colorLabel)") {
                    CentaurTaxonomyMenus.taxonomyMenuItems(options: colorOptions, clearTitle: "Clear Bag Color") { selected in
                        service.setBagColor(selected, for: [specimen])
                    }
                }
                .controlSize(.small)
                .fixedSize()

                Menu(tags.bikeBrandSource == .model ? "Brand: \(bikeLabel) (ML)" : "Brand: \(bikeLabel)") {
                    CentaurTaxonomyMenus.taxonomyMenuItems(options: bikeBrandOptions, clearTitle: "Clear Bike Brand") { selected in
                        service.setBikeBrand(selected, for: [specimen])
                    }
                }
                .controlSize(.small)
                .fixedSize()

                Spacer()

                if let top = prediction?.topCandidates.first,
                   specimen.bagOrigin == nil || service.autoAcceptedBagOriginIDs.contains(specimen.id) {
                    let topLabel = service.taxonomy.label(for: top.label, in: service.taxonomy.bagOrigin) ?? top.label
                    Button("Confirm \(topLabel)") {
                        updateBagOrigin(top.label, for: specimen)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .fixedSize()
                }

                if tags.hasAnyModelTag {
                    Button("Confirm ML") {
                        service.confirmModelTags(for: [specimen])
                    }
                    .controlSize(.small)
                    .fixedSize()
                }

                Button(specimen.status == .archived ? "Restore" : "Exclude") {
                    if specimen.status == .archived {
                        service.setStatus(.inbox, for: [specimen])
                    } else {
                        excludeAndAdvance(specimen)
                    }
                }
                .controlSize(.small)
                .fixedSize()

                Button("Triage") {
                    onOpenInTriage(specimen)
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func setZoomScale(_ scale: CGFloat) {
        withAnimation(.easeOut(duration: 0.14)) {
            zoomScale = min(max(scale, 1.0), 6.0)
            if zoomScale <= 1.01 {
                panOffset = .zero
                dragStartOffset = nil
            }
        }
    }

    private func neighborID(around specimen: Specimen) -> UUID? {
        if let idx = queue.firstIndex(where: { $0.id == specimen.id }) {
            if idx + 1 < queue.count {
                return queue[idx + 1].id
            } else if idx > 0 {
                return queue[idx - 1].id
            } else {
                return nil
            }
        }
        return queue.first(where: { $0.id != specimen.id })?.id
    }

    private func updateBagOrigin(_ label: String?, for specimen: Specimen) {
        let nextID = advanceOnOriginEdit ? neighborID(around: specimen) : nil
        service.setBagOrigin(label, for: [specimen])
        if advanceOnOriginEdit {
            if let nextID {
                currentSpecimenID = nextID
            } else {
                onClose()
            }
        }
    }

    private func excludeAndAdvance(_ specimen: Specimen) {
        let nextID = neighborID(around: specimen)
        service.setStatus(.archived, for: [specimen])
        if let nextID {
            currentSpecimenID = nextID
        } else {
            onClose()
        }
    }

    private func loadHighResImages(for specimenID: UUID) async {
        zoomScale = 1.0
        panOffset = .zero
        dragStartOffset = nil
        gestureStartScale = nil
        sourceImage = nil
        croppedImage = nil

        guard let specimen = queue.first(where: { $0.id == specimenID })
                ?? specimens.first(where: { $0.id == specimenID }),
              let heroID = specimen.heroCapture?.localIdentifier else {
            return
        }

        isLoading = true
        defer { isLoading = false }

        guard let loaded = await service.imageLoader.loadImage(
            localIdentifier: heroID,
            targetLongEdge: 2400,
            allowNetworkAccess: service.allowNetworkDownload
        ) else {
            return
        }
        guard !Task.isCancelled, currentSpecimenID == specimenID else { return }

        sourceImage = loaded

        let imgW = Double(max(loaded.width, 1))
        let imgH = Double(max(loaded.height, 1))
        let lockedCrop = specimen.framing.crop.enforcingAspectRatio(
            .fourByFive,
            imageWidth: imgW,
            imageHeight: imgH
        )
        let lockedFraming = FramingState(
            crop: lockedCrop,
            rotationDegrees: specimen.rotationDegrees,
            aspectRatio: .fourByFive
        )

        let renderedCrop = await Task.detached(priority: .userInitiated) {
            try? CropRenderer.renderCroppedCGImage(
                sourceImage: loaded,
                framing: lockedFraming,
                maxLongEdgePx: 2400
            )
        }.value

        guard !Task.isCancelled, currentSpecimenID == specimenID else { return }
        croppedImage = renderedCrop
    }

    private static func aspectFitSize(
        imageWidth: CGFloat,
        imageHeight: CGFloat,
        in container: CGSize
    ) -> CGSize {
        guard imageWidth > 0, imageHeight > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageWidth, container.height / imageHeight)
        return CGSize(width: imageWidth * scale, height: imageHeight * scale)
    }

    private static func clampedPan(
        _ raw: CGSize,
        viewport: CGSize,
        fitted: CGSize,
        scale: CGFloat
    ) -> CGSize {
        let maxX = max((fitted.width * scale - viewport.width) * 0.5, 0)
        let maxY = max((fitted.height * scale - viewport.height) * 0.5, 0)
        return CGSize(
            width: min(max(raw.width, -maxX), maxX),
            height: min(max(raw.height, -maxY), maxY)
        )
    }
}
