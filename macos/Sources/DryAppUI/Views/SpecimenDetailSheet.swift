import AppKit
import CoreGraphics
import DryCore
import SwiftUI

private enum DetailCanvasMode: String, CaseIterable, Sendable {
    case inspect = "Inspect"
    case crop = "Crop"
}

private enum InspectZoomMode: String, CaseIterable, Sendable {
    case saddleCrop = "Saddle Crop"
    case fullPhoto = "Full Photo"
}

extension Color {
    static func dryFromHex(_ hex: String?) -> Color? {
        guard let hex else { return nil }
        let trimmed = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard trimmed.count == 6, let value = UInt64(trimmed, radix: 16) else {
            return nil
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

/// Unified high-resolution inspection, crop framing, and Centaur correction sheet.
public struct SpecimenDetailSheet: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    public let queue: [Specimen]
    public let originOptions: [TaxonomyOption]
    public let colorOptions: [TaxonomyOption]
    public let bikeBrandOptions: [TaxonomyOption]
    public let onClose: () -> Void

    @State private var currentSpecimenID: UUID
    @State private var canvasMode: DetailCanvasMode = .inspect
    @State private var zoomMode: InspectZoomMode = .saddleCrop
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureStartScale: CGFloat?
    @State private var panOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize?

    @State private var sourceImage: CGImage?
    @State private var loadedHeroID: String?
    @State private var croppedImage: CGImage?
    @State private var isLoading: Bool = false

    @State private var isCropEditing: Bool = true
    @State private var guide: FramingGuide = .saddleSilhouette
    @State private var showDetailsGroup: Bool = false

    @FocusState private var isTextInputFocused: Bool

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        queue: [Specimen],
        originOptions: [TaxonomyOption],
        colorOptions: [TaxonomyOption],
        bikeBrandOptions: [TaxonomyOption],
        initialSpecimenID: UUID,
        onClose: @escaping () -> Void
    ) {
        self.service = service
        self.specimens = specimens
        self.queue = queue
        self.originOptions = originOptions
        self.colorOptions = colorOptions
        self.bikeBrandOptions = bikeBrandOptions
        self.onClose = onClose
        _currentSpecimenID = State(initialValue: initialSpecimenID)
    }

    private var currentSpecimen: Specimen? {
        queue.first(where: { $0.id == currentSpecimenID })
            ?? specimens.first(where: { $0.id == currentSpecimenID })
    }

    private var queueIndex: Int? {
        queue.firstIndex(where: { $0.id == currentSpecimenID })
    }

    private var displayedInspectImage: CGImage? {
        switch zoomMode {
        case .saddleCrop:
            return croppedImage ?? sourceImage
        case .fullPhoto:
            return sourceImage
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let specimen = currentSpecimen {
                topBar(for: specimen)
                Divider()

                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        if canvasMode == .inspect {
                            zoomToolbar
                            Divider()
                            inspectViewport
                        } else {
                            let hero = specimen.heroCapture
                            let orientedSize = CGSize(
                                width: max(hero?.orientedPixelWidth ?? 1, 1),
                                height: max(hero?.orientedPixelHeight ?? 1, 1)
                            )
                            FramingCanvasView(
                                image: sourceImage,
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
                        }

                        if specimen.sortedCaptures.count > 1 {
                            Divider()
                            captureFilmstrip(for: specimen)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()

                    inspectorSidebar(for: specimen)
                        .frame(width: 300)
                }
                .task(id: imageLoadTaskKey(for: specimen)) {
                    await loadAndRenderImages(for: specimen)
                }
            } else {
                ContentUnavailableView(
                    "Photo Unavailable",
                    systemImage: "photo",
                    description: Text("No photo is currently selected.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 960, idealWidth: 1120, minHeight: 680, idealHeight: 760)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress { press in
            handleKeyPress(press)
        }
    }

    private func imageLoadTaskKey(for specimen: Specimen) -> String {
        let heroID = specimen.heroCapture?.localIdentifier ?? "none"
        return "\(specimen.id.uuidString)#\(heroID)#\(specimen.cropX)#\(specimen.cropY)#\(specimen.cropWidth)#\(specimen.cropHeight)#\(specimen.rotationDegrees)"
    }

    private func topBar(for specimen: Specimen) -> some View {
        let idx = queueIndex
        let prevID: UUID? = idx.flatMap { $0 > 0 ? queue[$0 - 1].id : nil }
        let nextID: UUID? = idx.flatMap { $0 + 1 < queue.count ? queue[$0 + 1].id : nil }

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: specimen.displayNeighborhood)
                    .font(.headline)
                    .lineLimit(1)
                Text(specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let slug = specimen.slug {
                Text(verbatim: slug)
                    .font(.caption2.monospaced().weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .fixedSize()
            }

            Spacer()

            HStack(spacing: 6) {
                Button {
                    if let prevID {
                        currentSpecimenID = prevID
                    }
                } label: {
                    Label("Prev", systemImage: "chevron.left")
                }
                .disabled(prevID == nil)
                .controlSize(.small)
                .fixedSize()

                if let idx {
                    Text(verbatim: "\(idx + 1) / \(queue.count)")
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
                .controlSize(.small)
                .fixedSize()
            }

            Picker(selection: $canvasMode) {
                ForEach(DetailCanvasMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Button("Close") {
                onClose()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var zoomToolbar: some View {
        HStack(spacing: 10) {
            Picker(selection: $zoomMode) {
                ForEach(InspectZoomMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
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

            Spacer()

            HStack(spacing: 6) {
                Button {
                    setZoomScale(max(zoomScale - 0.5, 1.0))
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .disabled(zoomScale <= 1.01)
                .help("Zoom Out (-)")

                Slider(value: $zoomScale, in: 1.0...6.0)
                    .frame(width: 110)

                Button {
                    setZoomScale(min(zoomScale + 0.5, 6.0))
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .disabled(zoomScale >= 5.99)
                .help("Zoom In (=)")

                Text(verbatim: "\(Int((zoomScale * 100.0).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)

                Button("1x") { setZoomScale(1.0) }
                    .controlSize(.small)
                    .fixedSize()

                Button("2x") { setZoomScale(2.0) }
                    .controlSize(.small)
                    .fixedSize()

                Button("4x") { setZoomScale(4.0) }
                    .controlSize(.small)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var inspectViewport: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            ZStack {
                Color(white: 0.08)

                if let image = displayedInspectImage {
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
                        guard zoomScale > 1.01, let image = displayedInspectImage else { return }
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
                } else if let image = displayedInspectImage {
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

    private func captureFilmstrip(for specimen: Specimen) -> some View {
        let captures = specimen.sortedCaptures
        return ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 10) {
                ForEach(Array(captures.enumerated()), id: \.element.localIdentifier) { idx, capture in
                    DetailFilmstripCell(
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
                                currentSpecimenID = created.id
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
        let prediction = service.bagMLPredictions[specimen.id]
        let effectiveTags = service.effectiveTags(for: specimen)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                modelGuessBox(for: specimen, prediction: prediction, effectiveTags: effectiveTags)

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        TaxonomyFieldView(
                            title: "Bag Origin",
                            options: originOptions,
                            value: Binding(
                                get: { specimen.bagOrigin },
                                set: { service.setBagOrigin($0, for: [specimen]) }
                            ),
                            isFocused: $isTextInputFocused,
                            onCommit: {}
                        )
                        if effectiveTags.bagOriginSource == .model, let origin = effectiveTags.bagOrigin {
                            let label = service.taxonomy.label(for: origin, in: service.taxonomy.bagOrigin) ?? origin
                            Text(verbatim: "Model: \(label)")
                                .font(.caption2)
                                .foregroundStyle(.blue)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        TaxonomyFieldView(
                            title: "Bike Brand",
                            options: bikeBrandOptions,
                            value: Binding(
                                get: { specimen.bikeBrand },
                                set: { service.setBikeBrand($0, for: [specimen]) }
                            ),
                            isFocused: $isTextInputFocused,
                            onCommit: {}
                        )
                        if effectiveTags.bikeBrandSource == .model, let brand = effectiveTags.bikeBrand {
                            let label = service.taxonomy.label(for: brand, in: service.taxonomy.bikeBrand) ?? brand
                            Text(verbatim: "Model: \(label)")
                                .font(.caption2)
                                .foregroundStyle(.blue)
                        }
                    }

                    HStack(spacing: 8) {
                        if specimen.status == .archived {
                            Text("Excluded")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.orange.opacity(0.14), in: Capsule())

                            Spacer()

                            Button("Restore") {
                                service.setStatus(.inbox, for: [specimen])
                            }
                            .controlSize(.small)
                        } else {
                            Button("Exclude") {
                                excludeAndAdvance(specimen)
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.top, 2)
                }

                Divider()

                DisclosureGroup("Automatic & Details", isExpanded: $showDetailsGroup) {
                    detailsSection(for: specimen, effectiveTags: effectiveTags)
                        .padding(.top, 8)
                }
                .font(.caption.weight(.semibold))
            }
            .padding(14)
        }
        .background(.background)
    }

    @ViewBuilder
    private func modelGuessBox(
        for specimen: Specimen,
        prediction: BagMLPrediction?,
        effectiveTags: EffectiveSpecimenTags
    ) -> some View {
        let shouldShow = service.isPredictingSingleBagML
            || !(prediction?.topCandidates.isEmpty ?? true)
            || !(prediction?.matchedOCRTokens.isEmpty ?? true)
            || effectiveTags.hasAnyModelTag

        if shouldShow {
            VStack(alignment: .leading, spacing: 7) {
                if service.isPredictingSingleBagML && prediction == nil {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Analyzing bag...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if let top = prediction?.topCandidates.first {
                    let topLabel = service.taxonomy.label(for: top.label, in: service.taxonomy.bagOrigin) ?? top.label
                    let pct = Int((top.confidence * 100.0).rounded())
                    Text(verbatim: "Model Guess: \(topLabel) (\(pct)%)")
                        .font(.caption.weight(.semibold))
                    Text(verbatim: "Source: \(top.source.displayLabel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if effectiveTags.hasAnyModelTag {
                    Text("Model tags active on site")
                        .font(.caption.weight(.semibold))
                }

                if let ocr = prediction?.matchedOCRTokens, !ocr.isEmpty {
                    Text(verbatim: "OCR: \(ocr.joined(separator: ", "))")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if let candidates = prediction?.topCandidates, !candidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(candidates.enumerated()), id: \.element.label) { index, candidate in
                                let label = service.taxonomy.label(for: candidate.label, in: service.taxonomy.bagOrigin) ?? candidate.label
                                let pct = Int((candidate.confidence * 100.0).rounded())
                                Button {
                                    service.setBagOrigin(candidate.label, for: [specimen])
                                } label: {
                                    Text(verbatim: "\(label) \(pct)%")
                                        .font(.caption2.weight(index == 0 ? .semibold : .regular))
                                        .fixedSize()
                                }
                                .buttonStyle(.bordered)
                                .tint(index == 0 ? .accentColor : .secondary)
                                .controlSize(.mini)
                            }
                        }
                    }
                }

                if let top = prediction?.topCandidates.first,
                   isBlank(specimen.bagOrigin) || service.autoAcceptedBagOriginIDs.contains(specimen.id) {
                    let topLabel = service.taxonomy.label(for: top.label, in: service.taxonomy.bagOrigin) ?? top.label
                    Button("Confirm \(topLabel)") {
                        service.setBagOrigin(top.label, for: [specimen])
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else if effectiveTags.hasAnyModelTag {
                    Button("Confirm ML") {
                        service.confirmModelTags(for: [specimen])
                    }
                    .buttonStyle(.bordered)
                    .tint(.blue)
                    .controlSize(.small)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func detailsSection(
        for specimen: Specimen,
        effectiveTags: EffectiveSpecimenTags
    ) -> some View {
        let colorLabel = effectiveTags.bagColor.map {
            service.taxonomy.label(for: $0, in: service.taxonomy.bagColor) ?? $0
        }
        let colorPrefix = effectiveTags.bagColorSource == .model ? "Auto" : "Manual"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let swatch = Color.dryFromHex(effectiveTags.dominantColorHex) {
                    Circle()
                        .fill(swatch)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                }
                Text(verbatim: colorLabel.map { "\(colorPrefix): \($0)" } ?? "Auto: Unset")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            TaxonomyFieldView(
                title: "Override Bag Color",
                options: colorOptions,
                value: Binding(
                    get: { specimen.bagColor },
                    set: { service.setBagColor($0, for: [specimen]) }
                ),
                isFocused: $isTextInputFocused,
                onCommit: {}
            )

            TaxonomyFieldView(
                title: "Bag Type",
                options: service.taxonomy.mergedOptions(
                    base: service.taxonomy.bagType,
                    customValues: service.customValues(for: \.bagType)
                ),
                value: Binding(
                    get: { specimen.bagType },
                    set: { service.setBagType($0, for: [specimen]) }
                ),
                isFocused: $isTextInputFocused,
                onCommit: {}
            )

            VStack(alignment: .leading, spacing: 4) {
                Text("Integrity")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(
                    selection: Binding(
                        get: { specimen.integrity },
                        set: { service.setIntegrity($0, for: [specimen]) }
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

            VStack(alignment: .leading, spacing: 4) {
                Text("Neighborhood Override")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    "Neighborhood Override",
                    text: Binding(
                        get: { specimen.neighborhoodOverride ?? "" },
                        set: { service.setNeighborhoodOverride($0, for: specimen) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .focused($isTextInputFocused)
            }

            VStack(alignment: .leading, spacing: 3) {
                if let hero = specimen.heroCapture {
                    Text(verbatim: "Camera: \(hero.cameraProfile.displayLabel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let res = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx) {
                    HStack(spacing: 6) {
                        Text(verbatim: "Crop: \(res.croppedWidthPx)x\(res.croppedHeightPx) px")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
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
        }
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        guard !isTextInputFocused else { return .ignored }

        if press.modifiers.isEmpty {
            switch press.key {
            case .leftArrow:
                if let idx = queueIndex, idx > 0 {
                    currentSpecimenID = queue[idx - 1].id
                    return .handled
                }
            case .rightArrow:
                if let idx = queueIndex, idx + 1 < queue.count {
                    currentSpecimenID = queue[idx + 1].id
                    return .handled
                }
            default:
                break
            }

            let chars = press.characters.lowercased()
            if canvasMode == .inspect {
                switch chars {
                case "-":
                    setZoomScale(max(zoomScale - 0.5, 1.0))
                    return .handled
                case "=", "+":
                    setZoomScale(min(zoomScale + 0.5, 6.0))
                    return .handled
                case "0":
                    setZoomScale(1.0)
                    return .handled
                default:
                    break
                }
            } else {
                switch chars {
                case "c":
                    isCropEditing.toggle()
                    return .handled
                case "g":
                    guide = guide.next()
                    return .handled
                case "r":
                    if let specimen = currentSpecimen {
                        service.resetFraming(for: specimen)
                    }
                    return .handled
                default:
                    break
                }
            }
        }

        return .ignored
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

    private func excludeAndAdvance(_ specimen: Specimen) {
        let nextID: UUID?
        if let idx = queue.firstIndex(where: { $0.id == specimen.id }) {
            if idx + 1 < queue.count {
                nextID = queue[idx + 1].id
            } else if idx > 0 {
                nextID = queue[idx - 1].id
            } else {
                nextID = nil
            }
        } else {
            nextID = queue.first(where: { $0.id != specimen.id })?.id
        }

        service.setStatus(.archived, for: [specimen])
        if let nextID {
            currentSpecimenID = nextID
        } else {
            onClose()
        }
    }

    private func loadAndRenderImages(for specimen: Specimen) async {
        guard let heroID = specimen.heroCapture?.localIdentifier else {
            sourceImage = nil
            loadedHeroID = nil
            croppedImage = nil
            return
        }

        let needsSourceReload = loadedHeroID != heroID || sourceImage == nil
        let targetID = specimen.id
        if needsSourceReload {
            zoomScale = 1.0
            panOffset = .zero
            dragStartOffset = nil
            gestureStartScale = nil
            sourceImage = nil
            croppedImage = nil
            isLoading = true
        }

        let loaded: CGImage?
        if needsSourceReload {
            loaded = await service.imageLoader.loadImage(
                localIdentifier: heroID,
                targetLongEdge: 2400,
                allowNetworkAccess: service.allowNetworkDownload
            )
            isLoading = false
            guard !Task.isCancelled, currentSpecimenID == targetID else { return }
            sourceImage = loaded
            loadedHeroID = loaded == nil ? nil : heroID
        } else {
            loaded = sourceImage
        }

        guard let loaded else { return }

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

        guard !Task.isCancelled, currentSpecimenID == targetID else { return }
        croppedImage = renderedCrop

        await service.ensureBagMLPrediction(for: specimen)
    }

    private func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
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

private struct DetailFilmstripCell: View {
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
