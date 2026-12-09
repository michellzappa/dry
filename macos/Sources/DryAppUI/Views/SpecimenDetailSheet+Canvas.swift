import AppKit
import CoreGraphics
import DryCore
import SwiftUI

// Inspector top bar, zoom toolbar, image viewport, and Capture strip.
extension SpecimenDetailSheet {
    func topBar(for specimen: Specimen) -> some View {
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

    var zoomToolbar: some View {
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

    var inspectViewport: some View {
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

    func captureFilmstrip(for specimen: Specimen) -> some View {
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
}

struct DetailFilmstripCell: View {
    let indexNumber: Int
    let capture: Capture
    let isHero: Bool
    let canSplit: Bool
    let imageLoader: PhotoImageLoader
    let allowNetworkDownload: Bool
    let onSelectHero: () -> Void
    let onSplit: () -> Void

    @State var thumb: CGImage?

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

    var shortCameraLabel: String {
        switch capture.cameraProfile {
        case .iphone15Pro5x: return "15Pro 5x"
        case .iphoneAir2x: return "Air 2x"
        case .other: return capture.cameraModel ?? "Other"
        }
    }
}
