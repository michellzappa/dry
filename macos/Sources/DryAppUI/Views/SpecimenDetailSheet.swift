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

enum BagMLConfidenceStyle {
    static func tintColor(for confidence: Double) -> Color {
        if confidence >= 0.85 {
            return .green
        }
        if confidence >= 0.65 {
            return .blue
        }
        return .orange
    }

    static func percentText(for confidence: Double) -> String {
        let clamped = min(max(confidence, 0.0), 1.0)
        return "\(Int((clamped * 100.0).rounded()))%"
    }
}

extension CGImage {
    func dryCropping(normalizedCrop crop: NormalizedRect) -> CGImage {
        let cropRect = CGRect(
            x: crop.x * Double(width),
            y: crop.y * Double(height),
            width: max(crop.width * Double(width), 1),
            height: max(crop.height * Double(height), 1)
        ).integral
        return cropping(to: cropRect) ?? self
    }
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

/// Fast thumbnail-first 1-by-1 inspector with visible per-variable confidence scores and confirm/correct workflow.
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
    @State private var loadedEdgePx: Int = 0
    @State private var croppedImage: CGImage?
    @State private var isLoading: Bool = false
    @State private var isHDLoaded: Bool = false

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

    private var targetLoadEdge: Int {
        (canvasMode == .crop || isHDLoaded) ? 1600 : PhotoImageLoader.appThumbnailLongEdge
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
                        .frame(width: 330)
                }
                .task(id: currentSpecimenID) {
                    prefetchNeighborThumbnails(around: currentSpecimenID)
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
        .frame(minWidth: 980, idealWidth: 1140, minHeight: 700, idealHeight: 780)
        .focusable()
        .focusEffectDisabled()
        .onAppear {
            if let specimen = currentSpecimen {
                seedCachedThumbnailIfAvailable(for: specimen)
            }
        }
        .onChange(of: currentSpecimenID) { _, _ in
            if let specimen = currentSpecimen {
                seedCachedThumbnailIfAvailable(for: specimen)
            }
        }
        .onKeyPress { press in
            handleKeyPress(press)
        }
    }

    private func imageLoadTaskKey(for specimen: Specimen) -> String {
        let heroID = specimen.heroCapture?.localIdentifier ?? "none"
        return "\(specimen.id.uuidString)#\(heroID)#\(targetLoadEdge)#\(specimen.cropX)#\(specimen.cropY)#\(specimen.cropWidth)#\(specimen.cropHeight)#\(specimen.rotationDegrees)"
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

            Button {
                isHDLoaded = true
            } label: {
                Text(isHDLoaded ? "HD" : "Load HD")
                    .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(isHDLoaded ? .green : .secondary)
            .disabled(isHDLoaded)
            .controlSize(.small)
            .fixedSize()
            .help("Optional 1600px view (thumbnails load by default for speed)")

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
                    ProgressView("Loading thumbnail...")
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
        let idx = queueIndex
        let prevID: UUID? = idx.flatMap { $0 > 0 ? queue[$0 - 1].id : nil }
        let nextID: UUID? = idx.flatMap { $0 + 1 < queue.count ? queue[$0 + 1].id : nil }

        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if service.isPredictingSingleBagML && prediction == nil {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Analyzing bag features...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    bagOriginCard(for: specimen, prediction: prediction, effectiveTags: effectiveTags)

                    bagColorCard(for: specimen, effectiveTags: effectiveTags)

                    bikeBrandCard(for: specimen, effectiveTags: effectiveTags)

                    parkedFacingCard(for: specimen)

                    DisclosureGroup("More Details", isExpanded: $showDetailsGroup) {
                        detailsSection(for: specimen)
                            .padding(.top, 8)
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(14)
            }

            Divider()

            VStack(spacing: 8) {
                Button {
                    confirmAndAdvance(specimen)
                } label: {
                    Text(nextID != nil ? "Confirm & Next (↩)" : "Confirm & Done (↩)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                HStack(spacing: 8) {
                    Button {
                        if let prevID {
                            currentSpecimenID = prevID
                        }
                    } label: {
                        Label("Prev", systemImage: "chevron.left")
                    }
                    .disabled(prevID == nil)
                    .controlSize(.small)

                    Button {
                        if let nextID {
                            currentSpecimenID = nextID
                        }
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .disabled(nextID == nil)
                    .controlSize(.small)

                    Spacer()

                    if specimen.status == .archived {
                        Button("Restore") {
                            service.setStatus(.inbox, for: [specimen])
                        }
                        .controlSize(.small)
                    } else {
                        Button("Exclude (⌫)") {
                            excludeAndAdvance(specimen)
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(12)
            .background(.bar)
        }
        .background(.background)
    }

    private func variableConfidenceHeader(
        title: String,
        isVerified: Bool,
        confidence: Double?,
        isBelowThreshold: Bool = false
    ) -> some View {
        let clampedConf = isVerified ? 1.0 : min(max(confidence ?? 0.0, 0.0), 1.0)
        let badgeColor: Color = isVerified
            ? .green
            : (confidence.map { isBelowThreshold ? .orange : BagMLConfidenceStyle.tintColor(for: $0) } ?? .secondary)
        let badgeText: String = isVerified
            ? "Verified ✓"
            : (confidence.map { BagMLConfidenceStyle.percentText(for: $0) } ?? "Unset")

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(verbatim: badgeText)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(badgeColor.opacity(0.14), in: Capsule())
            }

            GeometryReader { barProxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.18))
                    if isVerified || confidence != nil {
                        Capsule()
                            .fill(badgeColor)
                            .frame(width: barProxy.size.width * clampedConf)
                    }
                }
            }
            .frame(height: 3)
        }
    }

    private func bagOriginCard(
        for specimen: Specimen,
        prediction: BagMLPrediction?,
        effectiveTags: EffectiveSpecimenTags
    ) -> some View {
        let isVerified = effectiveTags.bagOriginSource == .human
        let topCandidate = prediction?.topCandidates.first
        let displayedConf = effectiveTags.bagOriginConfidence ?? topCandidate?.confidence
        let isBelowThreshold = !isVerified && effectiveTags.bagOrigin == nil && topCandidate != nil
        let needsHumanConfirm = isBlank(specimen.bagOrigin) || service.autoAcceptedBagOriginIDs.contains(specimen.id)

        return VStack(alignment: .leading, spacing: 8) {
            variableConfidenceHeader(
                title: "Bag Origin",
                isVerified: isVerified,
                confidence: displayedConf,
                isBelowThreshold: isBelowThreshold
            )

            if let ocr = prediction?.matchedOCRTokens, !ocr.isEmpty {
                Text(verbatim: "OCR: \(ocr.joined(separator: ", "))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if needsHumanConfirm, let top = topCandidate {
                let topLabel = service.taxonomy.label(for: top.label, in: service.taxonomy.bagOrigin) ?? top.label
                let pctText = BagMLConfidenceStyle.percentText(for: top.confidence)
                Button("Confirm \(topLabel) (\(pctText))") {
                    service.setBagOrigin(top.label, for: [specimen])
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            let candidates = Array((prediction?.topCandidates ?? []).prefix(3))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(candidates.enumerated()), id: \.element.label) { index, candidate in
                        let label = service.taxonomy.label(for: candidate.label, in: service.taxonomy.bagOrigin) ?? candidate.label
                        let pct = BagMLConfidenceStyle.percentText(for: candidate.confidence)
                        let active = specimen.bagOrigin == candidate.label && !service.autoAcceptedBagOriginIDs.contains(specimen.id)
                        Button {
                            service.setBagOrigin(candidate.label, for: [specimen])
                        } label: {
                            Text(verbatim: "\(label) \(pct) (\(index + 1))")
                                .font(.caption2.weight(index == 0 ? .semibold : .regular))
                                .fixedSize()
                        }
                        .buttonStyle(.bordered)
                        .tint(active ? .green : (index == 0 ? .accentColor : .secondary))
                        .controlSize(.mini)
                    }

                    Button {
                        service.setBagOrigin("unbranded", for: [specimen])
                    } label: {
                        Text("Unbranded (U)")
                            .font(.caption2)
                            .fixedSize()
                    }
                    .buttonStyle(.bordered)
                    .tint(specimen.bagOrigin == "unbranded" ? .green : .secondary)
                    .controlSize(.mini)
                }
            }

            TaxonomyFieldView(
                title: "Set / Override Bag Origin",
                options: originOptions,
                value: Binding(
                    get: { specimen.bagOrigin },
                    set: { service.setBagOrigin($0, for: [specimen]) }
                ),
                isFocused: $isTextInputFocused,
                onCommit: {}
            )
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func bagColorCard(
        for specimen: Specimen,
        effectiveTags: EffectiveSpecimenTags
    ) -> some View {
        let isVerified = effectiveTags.bagColorSource == .human
        let colorLabel = effectiveTags.bagColor.map {
            service.taxonomy.label(for: $0, in: service.taxonomy.bagColor) ?? $0
        }

        return VStack(alignment: .leading, spacing: 8) {
            variableConfidenceHeader(
                title: "Bag Color",
                isVerified: isVerified,
                confidence: effectiveTags.bagColorConfidence
            )

            HStack(spacing: 6) {
                if let swatch = Color.dryFromHex(effectiveTags.dominantColorHex) {
                    Circle()
                        .fill(swatch)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                }
                Text(verbatim: colorLabel ?? "Unset")
                    .font(.caption.weight(.medium))

                Spacer()

                if effectiveTags.bagColorSource == .model, let colorLabel {
                    Button("Confirm \(colorLabel)") {
                        service.confirmModelTags(for: [specimen], fields: .bagColor)
                    }
                    .buttonStyle(.bordered)
                    .tint(.blue)
                    .controlSize(.mini)
                }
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
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func bikeBrandCard(
        for specimen: Specimen,
        effectiveTags: EffectiveSpecimenTags
    ) -> some View {
        let isVerified = effectiveTags.bikeBrandSource == .human
        let detail = service.bagMLBikeBrandDetails[specimen.id]
        let displayedConf = effectiveTags.bikeBrandConfidence ?? detail?.confidence
        let isBelowThreshold = !isVerified && effectiveTags.bikeBrand == nil && detail != nil
        let activeBrandID = effectiveTags.bikeBrand ?? detail?.brandID
        let activeBrandLabel = activeBrandID.map {
            service.taxonomy.label(for: $0, in: service.taxonomy.bikeBrand) ?? $0
        }

        return VStack(alignment: .leading, spacing: 8) {
            variableConfidenceHeader(
                title: "Bike Brand",
                isVerified: isVerified,
                confidence: displayedConf,
                isBelowThreshold: isBelowThreshold
            )

            if !isVerified, let detail, let brandLabel = activeBrandLabel {
                let pctText = BagMLConfidenceStyle.percentText(for: detail.confidence)
                HStack(spacing: 6) {
                    Text(verbatim: detail.meetsPublishThreshold ? "\(brandLabel) · \(detail.source.displayLabel)" : "\(brandLabel) · low conf")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Confirm \(brandLabel) (\(pctText))") {
                        service.setBikeBrand(detail.brandID, for: [specimen])
                    }
                    .buttonStyle(.bordered)
                    .tint(detail.meetsPublishThreshold ? .blue : .orange)
                    .controlSize(.mini)
                }
            } else if isVerified, let brandLabel = activeBrandLabel {
                Text(verbatim: brandLabel)
                    .font(.caption.weight(.medium))
            }

            TaxonomyFieldView(
                title: "Set / Override Bike Brand",
                options: bikeBrandOptions,
                value: Binding(
                    get: { specimen.bikeBrand },
                    set: { service.setBikeBrand($0, for: [specimen]) }
                ),
                isFocused: $isTextInputFocused,
                onCommit: {}
            )
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func parkedFacingCard(for specimen: Specimen) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("State & Facing")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("P/M · L/R")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ForEach(BikeState.allCases, id: \.self) { state in
                    let active = specimen.bikeState == state
                    let shortcutKey = state == .parked ? "P" : "M"
                    Button("\(state.displayLabel) (\(shortcutKey))") {
                        service.setBikeState(active ? nil : state, for: [specimen])
                    }
                    .buttonStyle(.bordered)
                    .tint(active ? .blue : .secondary)
                    .controlSize(.mini)
                }

                Spacer(minLength: 4)

                ForEach(SaddleFacing.allCases, id: \.self) { facing in
                    let active = specimen.saddleFacing == facing
                    let shortcutKey = facing == .left ? "L" : "R"
                    Button("\(facing.displayLabel) (\(shortcutKey))") {
                        service.setSaddleFacing(active ? nil : facing, for: [specimen])
                    }
                    .buttonStyle(.bordered)
                    .tint(active ? .green : .secondary)
                    .controlSize(.mini)
                }
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func detailsSection(for specimen: Specimen) -> some View {
        VStack(alignment: .leading, spacing: 10) {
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
        guard let specimen = currentSpecimen else { return .ignored }

        if press.modifiers.isEmpty {
            switch press.key {
            case .return:
                confirmAndAdvance(specimen)
                return .handled
            case .leftArrow:
                moveSelection(delta: -1)
                return .handled
            case .rightArrow:
                moveSelection(delta: 1)
                return .handled
            case .delete, .deleteForward:
                if specimen.status != .archived {
                    excludeAndAdvance(specimen)
                    return .handled
                }
            default:
                break
            }

            let chars = press.characters.lowercased()
            switch chars {
            case "j":
                moveSelection(delta: 1)
                return .handled
            case "k":
                moveSelection(delta: -1)
                return .handled
            case "u":
                service.setBagOrigin("unbranded", for: [specimen])
                return .handled
            case "p":
                service.setBikeState(specimen.bikeState == .parked ? nil : .parked, for: [specimen])
                return .handled
            case "m":
                service.setBikeState(specimen.bikeState == .mounted ? nil : .mounted, for: [specimen])
                return .handled
            case "l":
                service.setSaddleFacing(specimen.saddleFacing == .left ? nil : .left, for: [specimen])
                return .handled
            case "1", "2", "3":
                if let digit = Int(chars) {
                    let candidates = service.bagMLPredictions[specimen.id]?.topCandidates ?? []
                    if digit - 1 < candidates.count {
                        service.setBagOrigin(candidates[digit - 1].label, for: [specimen])
                        return .handled
                    }
                }
            default:
                break
            }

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
                case "r":
                    service.setSaddleFacing(specimen.saddleFacing == .right ? nil : .right, for: [specimen])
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
                    service.resetFraming(for: specimen)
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

    private func moveSelection(delta: Int) {
        guard let idx = queueIndex else { return }
        let target = idx + delta
        guard target >= 0 && target < queue.count else { return }
        currentSpecimenID = queue[target].id
    }

    private func confirmAndAdvance(_ specimen: Specimen) {
        let nextID = queueIndex.flatMap { $0 + 1 < queue.count ? queue[$0 + 1].id : nil }
        service.confirmModelTags(for: [specimen], fields: .all)
        if let nextID {
            currentSpecimenID = nextID
        } else {
            onClose()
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

    private func prefetchNeighborThumbnails(around id: UUID) {
        guard let idx = queue.firstIndex(where: { $0.id == id }) else { return }
        var neighborIDs: [String] = []
        if idx > 0, let prevHero = queue[idx - 1].heroCapture?.localIdentifier {
            neighborIDs.append(prevHero)
        }
        for offset in 1...3 where idx + offset < queue.count {
            if let nextHero = queue[idx + offset].heroCapture?.localIdentifier {
                neighborIDs.append(nextHero)
            }
        }
        service.imageLoader.prefetchThumbnails(
            localIdentifiers: neighborIDs,
            allowNetworkAccess: service.allowNetworkDownload
        )
    }

    private func seedCachedThumbnailIfAvailable(for specimen: Specimen) {
        isHDLoaded = false
        zoomScale = 1.0
        panOffset = .zero
        dragStartOffset = nil
        gestureStartScale = nil

        guard let heroID = specimen.heroCapture?.localIdentifier else {
            sourceImage = nil
            croppedImage = nil
            loadedHeroID = nil
            loadedEdgePx = 0
            return
        }

        let thumbEdge = PhotoImageLoader.appThumbnailLongEdge
        if let cached = service.imageLoader.cachedImage(localIdentifier: heroID, targetLongEdge: thumbEdge) {
            sourceImage = cached
            loadedHeroID = heroID
            loadedEdgePx = thumbEdge
            croppedImage = cached.dryCropping(normalizedCrop: specimen.framing.crop)
            isLoading = false
        } else {
            sourceImage = nil
            croppedImage = nil
            loadedHeroID = nil
            loadedEdgePx = 0
        }
    }

    private func loadAndRenderImages(for specimen: Specimen) async {
        guard let heroID = specimen.heroCapture?.localIdentifier else {
            sourceImage = nil
            loadedHeroID = nil
            loadedEdgePx = 0
            croppedImage = nil
            return
        }

        let desiredEdge = targetLoadEdge
        let needsReload = loadedHeroID != heroID || loadedEdgePx < desiredEdge || sourceImage == nil
        let targetID = specimen.id

        let loaded: CGImage?
        if needsReload {
            if sourceImage == nil {
                isLoading = true
            }
            loaded = await service.imageLoader.loadImage(
                localIdentifier: heroID,
                targetLongEdge: desiredEdge,
                allowNetworkAccess: service.allowNetworkDownload
            )
            isLoading = false
            guard !Task.isCancelled, currentSpecimenID == targetID else { return }
            sourceImage = loaded
            loadedHeroID = loaded == nil ? nil : heroID
            loadedEdgePx = loaded == nil ? 0 : desiredEdge
        } else {
            loaded = sourceImage
        }

        guard let loaded else { return }

        if abs(specimen.rotationDegrees) <= 0.01 {
            croppedImage = loaded.dryCropping(normalizedCrop: specimen.framing.crop)
        } else {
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
                    maxLongEdgePx: desiredEdge
                )
            }.value
            guard !Task.isCancelled, currentSpecimenID == targetID else { return }
            croppedImage = renderedCrop ?? loaded.dryCropping(normalizedCrop: specimen.framing.crop)
        }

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
