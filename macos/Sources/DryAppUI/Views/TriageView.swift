import CoreGraphics
import DryCore
import SwiftUI

/// Filter over Specimen statuses inside the Triage queue.
public enum TriageQueueFilter: String, CaseIterable, Sendable {
    case inbox
    case curated
    case archived
    case all

    public var displayLabel: String {
        switch self {
        case .inbox: return "Inbox"
        case .curated: return "Curated"
        case .archived: return "Archived"
        case .all: return "All"
        }
    }
}

/// Keyboard-first single-Specimen curation workspace.
public struct TriageView: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    @Binding public var selectedSpecimenID: UUID?

    @State private var queueFilter: TriageQueueFilter = .inbox
    @State private var isCropEditing: Bool = true
    @State private var guide: FramingGuide = .saddleSilhouette
    @State private var heroImage: CGImage?
    @State private var showMergeError: String?

    @FocusState private var isTextInputFocused: Bool

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        selectedSpecimenID: Binding<UUID?>
    ) {
        self.service = service
        self.specimens = specimens
        self._selectedSpecimenID = selectedSpecimenID
    }

    private var queue: [Specimen] {
        specimens.filter { specimen in
            switch queueFilter {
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
            alignSelectionToQueue()
        }
        .onChange(of: specimens.count) { _, _ in
            alignSelectionToQueue()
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
        HStack(spacing: 12) {
            Picker("Queue", selection: $queueFilter) {
                ForEach(TriageQueueFilter.allCases, id: \.self) { filter in
                    Text(filter.displayLabel).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)

            if let specimen = activeSpecimen, let idx = activeIndex {
                Text(verbatim: "\(idx + 1) / \(queue.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())

                if let slug = specimen.slug {
                    Text(verbatim: slug)
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                }

                Text(specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(verbatim: specimen.displayNeighborhood)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))

                if let hero = specimen.heroCapture {
                    Text(verbatim: hero.cameraProfile.displayLabel)
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                }

                if let res = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx) {
                    HStack(spacing: 4) {
                        Text(verbatim: "\(res.croppedWidthPx)x\(res.croppedHeightPx) px")
                            .font(.caption.monospacedDigit())
                        if res.belowResolutionFloor {
                            Label(
                                "Opt eq \(res.effectiveOpticalLongEdgePx)px < \(res.floorPx)px",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                        }
                    }
                }
            }

            Spacer()

            HStack(spacing: 6) {
                Button {
                    moveSelection(delta: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled((activeIndex ?? 0) <= 0)

                Button {
                    moveSelection(delta: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(activeIndex == nil || (activeIndex ?? 0) >= queue.count - 1)
            }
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
            }

            Divider()

            inspectorSidebar(for: specimen)
                .frame(width: 292)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Status")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(
                        "Status",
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
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Location")
                        .font(.caption.weight(.semibold))
                    if let stadsdeel = specimen.stadsdeelName, let wijk = specimen.wijkName, let buurt = specimen.buurtName {
                        Text(verbatim: "\(stadsdeel) · \(wijk) · \(buurt)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: specimen.displayNeighborhood)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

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

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Taxonomy")
                        .font(.caption.weight(.semibold))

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
                        onCommit: { service.saveAndBackup() }
                    )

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
                        onCommit: { service.saveAndBackup() }
                    )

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
                        onCommit: { service.saveAndBackup() }
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Integrity")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(
                            "Integrity",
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
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                    .focused($isTextInputFocused)
                    .onSubmit {
                        service.saveAndBackup()
                    }
                }

                Divider()

                aiSuggestionSection(for: specimen)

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
                        Button("Archive (⌫)") {
                            archiveAndAdvance(specimen)
                        }
                        .frame(maxWidth: .infinity)

                        Button("Curate (↩)") {
                            curateAndAdvance(specimen)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(14)
        }
        .background(.background)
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
                Text("AI Assist")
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
