import CoreGraphics
import DryCore
import SwiftUI

/// Filter over Specimen statuses inside the Triage queue.
public enum TriageQueueFilter: String, CaseIterable, Sendable {
    case live
    case inbox
    case curated
    case archived
    case all

    public var displayLabel: String {
        switch self {
        case .live: return "Live"
        case .inbox: return "Auto"
        case .curated: return "Refined"
        case .archived: return "Excluded"
        case .all: return "All"
        }
    }
}

/// Keyboard-first single-Specimen curation workspace.
public struct TriageView: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    @Binding public var selectedSpecimenID: UUID?

    @State private var queueFilter: TriageQueueFilter = .live
    @State private var isCropEditing: Bool = true
    @State private var guide: FramingGuide = .saddleSilhouette
    @State private var heroImage: CGImage?
    @State private var showMergeError: String?
    @State private var showNeighborhoodOverride: Bool = false

    @FocusState private var isTextInputFocused: Bool

    public let scopedSpecimenIDs: [UUID]?
    public let scopeLabel: String?
    public let onClearScope: () -> Void
    public let onOpenBagML: () -> Void

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        selectedSpecimenID: Binding<UUID?>,
        scopedSpecimenIDs: [UUID]? = nil,
        scopeLabel: String? = nil,
        onClearScope: @escaping () -> Void = {},
        onOpenBagML: @escaping () -> Void = {}
    ) {
        self.service = service
        self.specimens = specimens
        self._selectedSpecimenID = selectedSpecimenID
        self.scopedSpecimenIDs = scopedSpecimenIDs
        self.scopeLabel = scopeLabel
        self.onClearScope = onClearScope
        self.onOpenBagML = onOpenBagML
    }

    private var queue: [Specimen] {
        if let scopedSpecimenIDs {
            let byID = Dictionary(specimens.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return scopedSpecimenIDs.compactMap { byID[$0] }
        }
        return specimens.filter { specimen in
            switch queueFilter {
            case .live: return specimen.status != .archived
            case .inbox: return specimen.status == .inbox
            case .curated: return specimen.status == .curated
            case .archived: return specimen.status == .archived
            case .all: return true
            }
        }
    }

    private var activeSpecimen: Specimen? {
        if let selectedSpecimenID,
           let match = queue.first(where: { $0.id == selectedSpecimenID }) {
            return match
        }
        return queue.first
    }

    private var activeIndex: Int? {
        guard let activeSpecimen else { return nil }
        return queue.firstIndex(where: { $0.id == activeSpecimen.id })
    }

    public var body: some View {
        VStack(spacing: 0) {
            queueHeaderBar
            Divider()

            if let specimen = activeSpecimen {
                triageBody(for: specimen)
            } else {
                emptyQueueView
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress { press in
            handleKeyPress(press)
        }
        .background {
            hiddenModifierShortcuts
        }
        .onAppear {
            alignSelectionToQueue()
        }
        .onChange(of: queueFilter) { _, _ in
            if scopedSpecimenIDs != nil {
                onClearScope()
            }
            alignSelectionToQueue()
        }
        .onChange(of: scopedSpecimenIDs) { _, _ in
            alignSelectionToQueue()
        }
        .onChange(of: specimens.count) { _, _ in
            alignSelectionToQueue()
        }
        .onChange(of: selectedSpecimenID) { _, _ in
            let hasOverride = !(activeSpecimen?.neighborhoodOverride?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            showNeighborhoodOverride = hasOverride
        }
        .alert(
            "Merge Note",
            isPresented: Binding(
                get: { showMergeError != nil },
                set: { if !$0 { showMergeError = nil } }
            )
        ) {
            Button("OK") { showMergeError = nil }
        } message: {
            Text(showMergeError ?? "")
        }
    }

    private var queueHeaderBar: some View {
        HStack(spacing: 10) {
            Picker(selection: $queueFilter) {
                ForEach(TriageQueueFilter.allCases, id: \.self) { filter in
                    Text(filter.displayLabel).tag(filter)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            if let scopedSpecimenIDs {
                HStack(spacing: 4) {
                    Text(verbatim: "Filtered: \(scopeLabel ?? "\(scopedSpecimenIDs.count) bikes")")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Button {
                        onClearScope()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .help("Exit Filtered Queue")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.accentColor.opacity(0.16), in: Capsule())
                .fixedSize()
            }

            if let specimen = activeSpecimen, let idx = activeIndex {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text(verbatim: "\(idx + 1) / \(queue.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                            .fixedSize()

                        if let slug = specimen.slug {
                            Text(verbatim: slug)
                                .font(.caption.monospaced().weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                                .fixedSize()
                        }

                        Text(specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize()

                        Text(verbatim: specimen.displayNeighborhood)
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                            .fixedSize()

                        if let hero = specimen.heroCapture {
                            Text(verbatim: hero.cameraProfile.displayLabel)
                                .font(.caption2)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                                .fixedSize()
                        }

                        if let res = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx) {
                            HStack(spacing: 4) {
                                Text(verbatim: "\(res.croppedWidthPx)x\(res.croppedHeightPx) px")
                                    .font(.caption.monospacedDigit())
                                    .fixedSize()
                                if res.belowResolutionFloor {
                                    Label(
                                        "Opt eq \(res.effectiveOpticalLongEdgePx)px < \(res.floorPx)px",
                                        systemImage: "exclamationmark.triangle.fill"
                                    )
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .fixedSize()
                                }
                            }
                            .fixedSize()
                        }
                    }
                    .padding(.vertical, 1)
                }
            } else {
                Spacer()
            }

            HStack(spacing: 6) {
                Button {
                    moveSelection(delta: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled((activeIndex ?? 0) <= 0)
                .fixedSize()

                Button {
                    moveSelection(delta: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(activeIndex == nil || (activeIndex ?? 0) >= queue.count - 1)
                .fixedSize()
            }
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func triageBody(for specimen: Specimen) -> some View {
        let hero = specimen.heroCapture
        let orientedSize = CGSize(
            width: max(hero?.orientedPixelWidth ?? 1, 1),
            height: max(hero?.orientedPixelHeight ?? 1, 1)
        )
        let loadKey = "\(specimen.id.uuidString)#\(hero?.localIdentifier ?? "none")"

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                FramingCanvasView(
                    image: heroImage,
                    orientedSize: orientedSize,
                    framing: specimen.framing,
                    isCropEditing: isCropEditing,
                    guide: guide,
                    isMissingFromPhotos: specimen.hasMissingHero,
                    suggestedCrop: service.pendingSuggestion(for: specimen)?.crop,
                    onCommitFraming: { updated in
                        service.updateFraming(updated, for: specimen)
                    },
                    onToggleCropEditing: {
                        isCropEditing.toggle()
                    },
                    onCycleGuide: {
                        guide = guide.next()
                    },
                    onResetFraming: {
                        service.resetFraming(for: specimen)
                    }
                )

                Divider()

                captureFilmstrip(for: specimen)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: loadKey) {
                heroImage = nil
                guard let heroID = hero?.localIdentifier else { return }
                let loaded = await service.imageLoader.loadImage(
                    localIdentifier: heroID,
                    targetLongEdge: 2200,
                    allowNetworkAccess: service.allowNetworkDownload
                )
                if !Task.isCancelled {
                    heroImage = loaded
                }
                if !Task.isCancelled {
                    await service.ensureBagMLPrediction(for: specimen)
                }
            }

            Divider()

            inspectorSidebar(for: specimen)
                .frame(width: 312)
        }
    }

    private func captureFilmstrip(for specimen: Specimen) -> some View {
        let captures = specimen.sortedCaptures
        return ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 10) {
                ForEach(Array(captures.enumerated()), id: \.element.localIdentifier) { idx, capture in
                    FilmstripCell(
                        indexNumber: idx + 1,
                        capture: capture,
                        isHero: capture.localIdentifier == specimen.heroCapture?.localIdentifier,
                        canSplit: captures.count > 1,
                        imageLoader: service.imageLoader,
                        allowNetworkDownload: service.allowNetworkDownload,
                        onSelectHero: {
                            service.selectHero(captureId: capture.localIdentifier, for: specimen)
                        },
                        onSplit: {
                            if let created = service.splitCapture(capture, from: specimen) {
                                selectedSpecimenID = created.id
                            }
                        }
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(height: 118)
        .background(.background)
    }

    private func inspectorSidebar(for specimen: Specimen) -> some View {
        let hasOverride = !(specimen.neighborhoodOverride?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let mlPrediction = service.bagMLPredictions[specimen.id]
        let effectiveTags = service.effectiveTags(for: specimen)

        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Status")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(
                            selection: Binding(
                                get: { specimen.status },
                                set: { newStatus in
                                    service.setStatus(newStatus, for: specimen)
                                }
                            )
                        ) {
                            ForEach(SpecimenStatus.allCases, id: \.self) { status in
                                Text(status.displayLabel).tag(status)
                            }
                        } label: {
                            EmptyView()
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Location")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Button(showNeighborhoodOverride || hasOverride ? "Hide Override" : "Override") {
                                showNeighborhoodOverride.toggle()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                            .controlSize(.mini)
                        }

                        if let stadsdeel = specimen.stadsdeelName, let wijk = specimen.wijkName, let buurt = specimen.buurtName {
                            Text(verbatim: "\(stadsdeel) · \(wijk) · \(buurt)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(verbatim: specimen.displayNeighborhood)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if showNeighborhoodOverride || hasOverride {
                            TextField(
                                "Neighborhood Override",
                                text: Binding(
                                    get: { specimen.neighborhoodOverride ?? "" },
                                    set: { newValue in
                                        service.setNeighborhoodOverride(newValue, for: specimen)
                                    }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .focused($isTextInputFocused)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Taxonomy")
                            .font(.caption.weight(.semibold))

                        TaxonomyFieldView(
                            title: "Bag Origin",
                            options: service.taxonomy.mergedOptions(
                                base: service.taxonomy.bagOrigin,
                                customValues: service.customValues(for: \.bagOrigin)
                            ),
                            value: Binding(
                                get: { specimen.bagOrigin },
                                set: { specimen.bagOrigin = $0 }
                            ),
                            isFocused: $isTextInputFocused,
                            onCommit: { service.notifyBagOriginChanged(for: specimen) }
                        )

                        bagMLStrip(for: specimen, prediction: mlPrediction, effectiveTags: effectiveTags)

                        VStack(alignment: .leading, spacing: 4) {
                            TaxonomyFieldView(
                                title: "Bag Color",
                                options: service.taxonomy.mergedOptions(
                                    base: service.taxonomy.bagColor,
                                    customValues: service.customValues(for: \.bagColor)
                                ),
                                value: Binding(
                                    get: { specimen.bagColor },
                                    set: { specimen.bagColor = $0 }
                                ),
                                isFocused: $isTextInputFocused,
                                onCommit: {
                                    service.saveAndBackup()
                                    service.recomputeBagMLPredictions()
                                }
                            )

                            if effectiveTags.bagColorSource == .model, let colorID = effectiveTags.bagColor {
                                let label = service.taxonomy.label(for: colorID, in: service.taxonomy.bagColor) ?? colorID
                                Button {
                                    service.confirmModelTags(for: [specimen], fields: .bagColor)
                                } label: {
                                    Text(verbatim: "Live ML: \(label) · Confirm")
                                        .font(.caption2)
                                }
                                .buttonStyle(.bordered)
                                .tint(.blue)
                                .controlSize(.mini)
                            } else if isBlank(specimen.bagColor), let colorGuess = service.bagMLColorPredictions[specimen.id] {
                                let label = service.taxonomy.label(for: colorGuess.colorID, in: service.taxonomy.bagColor) ?? colorGuess.colorID
                                Button {
                                    service.setBagColor(colorGuess.colorID, for: [specimen])
                                } label: {
                                    Text(verbatim: "Auto color: \(label)")
                                        .font(.caption2)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        TaxonomyFieldView(
                            title: "Bag Type",
                            options: service.taxonomy.mergedOptions(
                                base: service.taxonomy.bagType,
                                customValues: service.customValues(for: \.bagType)
                            ),
                            value: Binding(
                                get: { specimen.bagType },
                                set: { specimen.bagType = $0 }
                            ),
                            isFocused: $isTextInputFocused,
                            onCommit: { service.saveAndBackup() }
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            TaxonomyFieldView(
                                title: "Bike Brand",
                                options: service.taxonomy.mergedOptions(
                                    base: service.taxonomy.bikeBrand,
                                    customValues: service.customValues(for: \.bikeBrand)
                                ),
                                value: Binding(
                                    get: { specimen.bikeBrand },
                                    set: { specimen.bikeBrand = $0 }
                                ),
                                isFocused: $isTextInputFocused,
                                onCommit: {
                                    service.saveAndBackup()
                                    service.recomputeBagMLPredictions()
                                }
                            )

                            if effectiveTags.bikeBrandSource == .model, let brandID = effectiveTags.bikeBrand {
                                let label = service.taxonomy.label(for: brandID, in: service.taxonomy.bikeBrand) ?? brandID
                                Button {
                                    service.confirmModelTags(for: [specimen], fields: .bikeBrand)
                                } label: {
                                    Text(verbatim: "Live ML: \(label) · Confirm")
                                        .font(.caption2)
                                }
                                .buttonStyle(.bordered)
                                .tint(.blue)
                                .controlSize(.mini)
                            } else if isBlank(specimen.bikeBrand),
                               let brandGuess = service.bagMLBikeBrandPredictions[specimen.id] ?? mlPrediction?.predictedBikeBrand {
                                let label = service.taxonomy.label(for: brandGuess, in: service.taxonomy.bikeBrand) ?? brandGuess
                                Button {
                                    service.acceptBagMLBikeBrand(brandGuess, for: specimen)
                                } label: {
                                    Text(verbatim: "Auto brand: \(label)")
                                        .font(.caption2)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Integrity")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker(
                                selection: Binding(
                                    get: { specimen.integrity },
                                    set: { newValue in
                                        specimen.integrity = newValue
                                        service.saveAndBackup()
                                    }
                                )
                            ) {
                                Text("Unset").tag(Optional<BagIntegrity>.none)
                                ForEach(BagIntegrity.allCases, id: \.self) { item in
                                    Text(item.displayLabel).tag(Optional(item))
                                }
                            } label: {
                                EmptyView()
                            }
                            .labelsHidden()
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Notes")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(
                            "Field notes",
                            text: Binding(
                                get: { specimen.notes ?? "" },
                                set: { newValue in
                                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                    specimen.notes = trimmed.isEmpty ? nil : newValue
                                }
                            ),
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .focused($isTextInputFocused)
                        .onSubmit {
                            service.saveAndBackup()
                        }
                    }

                    Divider()

                    aiSuggestionSection(for: specimen)
                }
                .padding(14)
            }

            Divider()

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button("Split (⌥S)") {
                        splitActiveHero(specimen)
                    }
                    .disabled(specimen.captures.count <= 1)
                    .frame(maxWidth: .infinity)

                    Button("Merge Prev (⌘M)") {
                        mergeWithPrevious(specimen)
                    }
                    .disabled((activeIndex ?? 0) <= 0)
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 8) {
                    Button("Exclude (⌫)") {
                        archiveAndAdvance(specimen)
                    }
                    .frame(maxWidth: .infinity)

                    Button("Mark Refined (↩)") {
                        curateAndAdvance(specimen)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(12)
            .background(.background)
        }
        .background(.background)
    }

    @ViewBuilder
    private func bagMLStrip(
        for specimen: Specimen,
        prediction: BagMLPrediction?,
        effectiveTags: EffectiveSpecimenTags
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if effectiveTags.bagOriginSource == .model, let origin = effectiveTags.bagOrigin {
                let originLabel = service.taxonomy.label(for: origin, in: service.taxonomy.bagOrigin) ?? origin
                HStack(spacing: 6) {
                    Text(verbatim: "Live on site: \(originLabel)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.blue)
                    Spacer()
                    Button("Confirm") {
                        service.confirmModelTags(for: [specimen], fields: .bagOrigin)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2.weight(.semibold))
                }
            }

            if service.isPredictingSingleBagML && prediction == nil {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Analyzing bag...")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else if let prediction {
                if !prediction.matchedOCRTokens.isEmpty {
                    Text(verbatim: "OCR text: \(prediction.matchedOCRTokens.joined(separator: ", "))")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if !prediction.topCandidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(prediction.topCandidates.enumerated()), id: \.element.label) { index, candidate in
                                let label = service.taxonomy.label(for: candidate.label, in: service.taxonomy.bagOrigin) ?? candidate.label
                                let pct = Int((candidate.confidence * 100.0).rounded())
                                let shortcutTag = (index == 0 && isBlank(specimen.bagOrigin)) ? " (B)" : ""
                                let title = "\(label) \(pct)%\(shortcutTag)"
                                Button {
                                    service.acceptBagMLOrigin(candidate.label, for: specimen)
                                } label: {
                                    Text(verbatim: title)
                                        .font(.caption2.weight(index == 0 ? .semibold : .regular))
                                        .fixedSize()
                                }
                                .buttonStyle(.bordered)
                                .tint(index == 0 ? .accentColor : .secondary)
                                .controlSize(.mini)
                                .help("Source: \(candidate.source.displayLabel)")
                            }
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        Text("No bag match yet.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button("Train (⌘L)") {
                            onOpenBagML()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption2)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    Text("Tag brands or run Batch Scan.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Train (⌘L)") {
                        onOpenBagML()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
    }

    private func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }

    private var emptyQueueView: some View {
        ContentUnavailableView(
            "No \(queueFilter.displayLabel) Specimens",
            systemImage: "tray",
            description: Text("Switch queue filter or run Sync to ingest new BikeBags photos.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var hiddenModifierShortcuts: some View {
        Group {
            Button("") {
                if let specimen = activeSpecimen {
                    curateAndAdvance(specimen)
                }
            }
            .keyboardShortcut(.return, modifiers: .command)

            Button("") {
                if let specimen = activeSpecimen {
                    archiveAndAdvance(specimen)
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)

            Button("") {
                if let specimen = activeSpecimen {
                    splitActiveHero(specimen)
                }
            }
            .keyboardShortcut("s", modifiers: .option)

            Button("") {
                if let specimen = activeSpecimen {
                    mergeWithPrevious(specimen)
                }
            }
            .keyboardShortcut("m", modifiers: .command)

            Button("") {
                if let specimen = activeSpecimen {
                    service.acceptAllSuggestions(for: specimen)
                }
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        guard !isTextInputFocused else { return .ignored }
        guard let specimen = activeSpecimen else { return .ignored }

        if press.modifiers.isEmpty {
            switch press.key {
            case .return:
                curateAndAdvance(specimen)
                return .handled
            case .delete, .deleteForward:
                archiveAndAdvance(specimen)
                return .handled
            case .rightArrow:
                moveSelection(delta: 1)
                return .handled
            case .leftArrow:
                moveSelection(delta: -1)
                return .handled
            default:
                break
            }

            let chars = press.characters.lowercased()
            if chars.count == 1, let digit = Int(chars), (1...9).contains(digit) {
                let captures = specimen.sortedCaptures
                if digit <= captures.count {
                    service.selectHero(
                        captureId: captures[digit - 1].localIdentifier,
                        for: specimen
                    )
                }
                return .handled
            }

            switch chars {
            case "b":
                if let topOrigin = service.bagMLPredictions[specimen.id]?.topCandidates.first?.label {
                    service.acceptBagMLOrigin(topOrigin, for: specimen)
                }
                return .handled
            case "c":
                isCropEditing.toggle()
                return .handled
            case "g":
                guide = guide.next()
                return .handled
            case "r":
                service.resetFraming(for: specimen)
                return .handled
            case "a":
                Task {
                    await service.requestSuggestion(for: specimen)
                }
                return .handled
            case "j":
                moveSelection(delta: 1)
                return .handled
            case "k":
                moveSelection(delta: -1)
                return .handled
            default:
                break
            }
        }

        return .ignored
    }

    private func curateAndAdvance(_ specimen: Specimen) {
        let nextID = nextSpecimenIDAfterRemoval(current: specimen)
        service.setStatus(.curated, for: specimen)
        if queueFilter == .inbox {
            selectedSpecimenID = nextID
        } else {
            moveSelection(delta: 1)
        }
    }

    private func archiveAndAdvance(_ specimen: Specimen) {
        let nextID = nextSpecimenIDAfterRemoval(current: specimen)
        service.setStatus(.archived, for: specimen)
        if queueFilter != .all && queueFilter != .archived {
            selectedSpecimenID = nextID
        } else {
            moveSelection(delta: 1)
        }
    }

    private func splitActiveHero(_ specimen: Specimen) {
        guard specimen.captures.count > 1, let hero = specimen.heroCapture else { return }
        if let created = service.splitCapture(hero, from: specimen) {
            selectedSpecimenID = created.id
        }
    }

    private func mergeWithPrevious(_ specimen: Specimen) {
        guard let idx = activeIndex, idx > 0 else {
            showMergeError = "No previous Specimen in the current queue to merge into."
            return
        }
        let target = queue[idx - 1]
        service.mergeSpecimen(specimen, into: target)
        selectedSpecimenID = target.id
    }

    private func nextSpecimenIDAfterRemoval(current: Specimen) -> UUID? {
        guard let idx = queue.firstIndex(where: { $0.id == current.id }) else {
            return queue.first?.id
        }
        if idx + 1 < queue.count {
            return queue[idx + 1].id
        }
        if idx > 0 {
            return queue[idx - 1].id
        }
        return nil
    }

    private func moveSelection(delta: Int) {
        guard !queue.isEmpty else {
            selectedSpecimenID = nil
            return
        }
        let currentIdx = activeIndex ?? 0
        let targetIdx = min(max(currentIdx + delta, 0), queue.count - 1)
        selectedSpecimenID = queue[targetIdx].id
    }

    private func alignSelectionToQueue() {
        guard !queue.isEmpty else {
            selectedSpecimenID = nil
            return
        }
        if let selectedSpecimenID, queue.contains(where: { $0.id == selectedSpecimenID }) {
            return
        }
        selectedSpecimenID = queue.first?.id
    }

    @ViewBuilder
    private func aiSuggestionSection(for specimen: Specimen) -> some View {
        let suggestion = service.pendingSuggestion(for: specimen)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cloud AI")
                    .font(.caption.weight(.semibold))
                Spacer()
                if service.isRequestingSuggestion {
                    ProgressView().controlSize(.small)
                }
                Button("Suggest (A)") {
                    Task {
                        await service.requestSuggestion(for: specimen)
                    }
                }
                .controlSize(.small)
                .disabled(service.isRequestingSuggestion)
            }

            if let error = service.suggestionError {
                Text(verbatim: error)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            if let suggestion {
                VStack(alignment: .leading, spacing: 6) {
                    if suggestion.crop != nil {
                        Button("Apply AI Crop") {
                            service.acceptSuggestedCrop(for: specimen)
                        }
                        .controlSize(.small)
                    }

                    suggestionChipRow(
                        label: "Brand",
                        proposed: suggestion.bikeBrand,
                        currentIsEmpty: (specimen.bikeBrand ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        service.acceptSuggestedTag("bikeBrand", for: specimen)
                    }

                    suggestionChipRow(
                        label: "Origin",
                        proposed: suggestion.bagOrigin,
                        currentIsEmpty: (specimen.bagOrigin ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        service.acceptSuggestedTag("bagOrigin", for: specimen)
                    }

                    suggestionChipRow(
                        label: "Type",
                        proposed: suggestion.bagType,
                        currentIsEmpty: (specimen.bagType ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        service.acceptSuggestedTag("bagType", for: specimen)
                    }

                    suggestionChipRow(
                        label: "Color",
                        proposed: suggestion.bagColor,
                        currentIsEmpty: (specimen.bagColor ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                    ) {
                        service.acceptSuggestedTag("bagColor", for: specimen)
                    }

                    suggestionChipRow(
                        label: "Integrity",
                        proposed: suggestion.integrity?.displayLabel,
                        currentIsEmpty: specimen.integrity == nil
                    ) {
                        service.acceptSuggestedTag("integrity", for: specimen)
                    }

                    HStack(spacing: 8) {
                        Button("Accept All (⌘⇧A)") {
                            service.acceptAllSuggestions(for: specimen)
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)

                        Button("Dismiss") {
                            service.dismissSuggestion(for: specimen)
                        }
                        .controlSize(.small)
                    }
                }
                .padding(8)
                .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    @ViewBuilder
    private func suggestionChipRow(
        label: String,
        proposed: String?,
        currentIsEmpty: Bool,
        onAccept: @escaping () -> Void
    ) -> some View {
        if let proposed, currentIsEmpty {
            HStack {
                Text(verbatim: "\(label): \(proposed)")
                    .font(.caption2)
                Spacer()
                Button("Use") {
                    onAccept()
                }
                .controlSize(.mini)
            }
        }
    }
}

private struct FilmstripCell: View {
    let indexNumber: Int
    let capture: Capture
    let isHero: Bool
    let canSplit: Bool
    let imageLoader: PhotoImageLoader
    let allowNetworkDownload: Bool
    let onSelectHero: () -> Void
    let onSplit: () -> Void

    @State private var thumb: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.quaternary)
                    .frame(width: 84, height: 84)
                    .overlay {
                        if let thumb {
                            Image(decorative: thumb, scale: 1.0)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 84, height: 84)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(isHero ? Color.accentColor : Color.clear, lineWidth: 3)
                    )

                Text(verbatim: "\(indexNumber)")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.white)
                    .padding(4)

                if capture.missingFromPhotos {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .padding(4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .onTapGesture {
                onSelectHero()
            }
            .contextMenu {
                Button("Pick as Hero") {
                    onSelectHero()
                }
                if canSplit {
                    Button("Split into New Specimen") {
                        onSplit()
                    }
                }
            }

            HStack(spacing: 4) {
                Text(verbatim: shortCameraLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if canSplit {
                    Button {
                        onSplit()
                    } label: {
                        Image(systemName: "scissors")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .help("Split Capture into new Specimen")
                }
            }
            .frame(width: 84)
        }
        .task(id: capture.localIdentifier) {
            thumb = await imageLoader.loadImage(
                localIdentifier: capture.localIdentifier,
                targetLongEdge: 240,
                allowNetworkAccess: allowNetworkDownload
            )
        }
    }

    private var shortCameraLabel: String {
        switch capture.cameraProfile {
        case .iphone15Pro5x: return "15Pro 5x"
        case .iphoneAir2x: return "Air 2x"
        case .other: return capture.cameraModel ?? "Other"
        }
    }
}
