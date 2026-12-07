import CoreGraphics
import DryCore
import SwiftUI

/// Overlay guides available in the Framing canvas.
public enum FramingGuide: String, CaseIterable, Sendable {
    case saddleSilhouette
    case thirds
    case none

    public var displayLabel: String {
        switch self {
        case .saddleSilhouette: return "Saddle"
        case .thirds: return "Thirds"
        case .none: return "Off"
        }
    }

    public func next() -> FramingGuide {
        switch self {
        case .saddleSilhouette: return .thirds
        case .thirds: return .none
        case .none: return .saddleSilhouette
        }
    }
}

/// Minimal typological side/three-quarter saddle guide overlay to align 5x optical and 2x digital shots.
public struct SaddleSilhouetteGuide: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = rect.midX
        let cy = rect.midY
        let saddleW = rect.width * 0.44
        let saddleH = rect.height * 0.16

        let leftX = cx - saddleW * 0.50
        let rightX = cx + saddleW * 0.50
        let midX = cx + saddleW * 0.04
        let deckY = cy - saddleH * 0.10
        let noseTipY = cy - saddleH * 0.05
        let rearCrestY = cy - saddleH * 0.68
        let bellyY = cy + saddleH * 0.50

        // Side/three-quarter saddle profile: tapered nose left, gently raised skirt right.
        path.move(to: CGPoint(x: leftX, y: noseTipY))
        path.addCurve(
            to: CGPoint(x: rightX - saddleW * 0.04, y: rearCrestY),
            control1: CGPoint(x: leftX + saddleW * 0.30, y: deckY),
            control2: CGPoint(x: midX + saddleW * 0.16, y: deckY - saddleH * 0.15)
        )
        path.addQuadCurve(
            to: CGPoint(x: rightX, y: bellyY - saddleH * 0.10),
            control: CGPoint(x: rightX + saddleW * 0.05, y: rearCrestY + saddleH * 0.35)
        )
        path.addCurve(
            to: CGPoint(x: leftX + saddleW * 0.12, y: bellyY - saddleH * 0.25),
            control1: CGPoint(x: rightX - saddleW * 0.20, y: bellyY + saddleH * 0.20),
            control2: CGPoint(x: midX, y: bellyY)
        )
        path.addQuadCurve(
            to: CGPoint(x: leftX, y: noseTipY),
            control: CGPoint(x: leftX, y: noseTipY + saddleH * 0.35)
        )
        path.closeSubpath()

        // Short seatpost reference stub centered underneath the saddle rails.
        let postTopY = bellyY - saddleH * 0.12
        let postBottomY = cy + rect.height * 0.24
        let postHalfW = saddleW * 0.055
        path.move(to: CGPoint(x: cx - postHalfW, y: postTopY))
        path.addLine(to: CGPoint(x: cx - postHalfW, y: postBottomY))
        path.move(to: CGPoint(x: cx + postHalfW, y: postTopY))
        path.addLine(to: CGPoint(x: cx + postHalfW, y: postBottomY))

        // Subtle horizontal and vertical center alignment ticks.
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.08, y: cy))
        path.addLine(to: CGPoint(x: leftX - saddleW * 0.10, y: cy))
        path.move(to: CGPoint(x: rightX + saddleW * 0.10, y: cy))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: cy))

        path.move(to: CGPoint(x: cx, y: rect.minY + rect.height * 0.14))
        path.addLine(to: CGPoint(x: cx, y: rearCrestY - saddleH * 0.35))

        return path
    }
}

private enum CropCorner {
    case topLeft, topRight, bottomLeft, bottomRight
}

/// Interactive aspect-locked crop and straighten canvas for Triage.
public struct FramingCanvasView: View {
    public let image: CGImage?
    public let orientedSize: CGSize
    public let framing: FramingState
    public let isCropEditing: Bool
    public let guide: FramingGuide
    public let isMissingFromPhotos: Bool
    public let suggestedCrop: NormalizedRect?

    public let onCommitFraming: (FramingState) -> Void
    public let onToggleCropEditing: () -> Void
    public let onCycleGuide: () -> Void
    public let onResetFraming: () -> Void

    @State private var draftFraming: FramingState
    @State private var dragStartCrop: NormalizedRect?

    public init(
        image: CGImage?,
        orientedSize: CGSize,
        framing: FramingState,
        isCropEditing: Bool,
        guide: FramingGuide,
        isMissingFromPhotos: Bool,
        suggestedCrop: NormalizedRect? = nil,
        onCommitFraming: @escaping (FramingState) -> Void,
        onToggleCropEditing: @escaping () -> Void,
        onCycleGuide: @escaping () -> Void,
        onResetFraming: @escaping () -> Void
    ) {
        self.image = image
        self.orientedSize = orientedSize
        self.framing = framing
        self.isCropEditing = isCropEditing
        self.guide = guide
        self.isMissingFromPhotos = isMissingFromPhotos
        self.suggestedCrop = suggestedCrop
        self.onCommitFraming = onCommitFraming
        self.onToggleCropEditing = onToggleCropEditing
        self.onCycleGuide = onCycleGuide
        self.onResetFraming = onResetFraming
        let lockedCrop = framing.crop.enforcingAspectRatio(
            .fourByFive,
            imageWidth: max(orientedSize.width, 1),
            imageHeight: max(orientedSize.height, 1)
        )
        self._draftFraming = State(
            initialValue: FramingState(
                crop: lockedCrop,
                rotationDegrees: framing.rotationDegrees,
                aspectRatio: .fourByFive
            )
        )
    }

    public var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let displayRect = fittedImageRect(in: proxy.size)
                ZStack {
                    Color.black.opacity(0.92)

                    if let image {
                        Image(decorative: image, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .rotationEffect(.degrees(draftFraming.rotationDegrees))
                            .frame(width: displayRect.width, height: displayRect.height)
                            .clipped()
                            .position(x: displayRect.midX, y: displayRect.midY)

                        cropOverlay(in: displayRect)
                    } else if isMissingFromPhotos {
                        ContentUnavailableView(
                            "Missing From Apple Photos",
                            systemImage: "exclamationmark.triangle",
                            description: Text("This Capture is no longer in the watched album.")
                        )
                    } else {
                        ProgressView("Loading image...")
                            .tint(.white)
                            .foregroundStyle(.white)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(10)

            Divider()

            framingControlsBar
        }
        .onChange(of: framing) { _, newValue in
            if dragStartCrop == nil {
                let lockedCrop = newValue.crop.enforcingAspectRatio(
                    .fourByFive,
                    imageWidth: max(orientedSize.width, 1),
                    imageHeight: max(orientedSize.height, 1)
                )
                draftFraming = FramingState(
                    crop: lockedCrop,
                    rotationDegrees: newValue.rotationDegrees,
                    aspectRatio: .fourByFive
                )
            }
        }
    }

    @ViewBuilder
    private func cropOverlay(in imageRect: CGRect) -> some View {
        let crop = draftFraming.crop
        let cropBox = CGRect(
            x: imageRect.minX + crop.x * imageRect.width,
            y: imageRect.minY + crop.y * imageRect.height,
            width: crop.width * imageRect.width,
            height: crop.height * imageRect.height
        )

        // Dimmed mask outside active crop rectangle.
        Canvas { context, size in
            var fullPath = Path(CGRect(origin: .zero, size: size))
            fullPath.addRect(cropBox)
            context.fill(
                fullPath,
                with: .color(.black.opacity(isCropEditing ? 0.52 : 0.65)),
                style: FillStyle(eoFill: true)
            )
        }
        .allowsHitTesting(false)

        // Guide overlay inside cropBox.
        guideOverlay(in: cropBox)
            .allowsHitTesting(false)

        if let suggestedCrop {
            let ghostBox = CGRect(
                x: imageRect.minX + suggestedCrop.x * imageRect.width,
                y: imageRect.minY + suggestedCrop.y * imageRect.height,
                width: suggestedCrop.width * imageRect.width,
                height: suggestedCrop.height * imageRect.height
            )
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .strokeBorder(
                        Color.cyan.opacity(0.9),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
                Text("AI")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.cyan.opacity(0.85), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.black)
                    .padding(4)
            }
            .frame(width: ghostBox.width, height: ghostBox.height)
            .position(x: ghostBox.midX, y: ghostBox.midY)
            .allowsHitTesting(false)
        }

        // Crop frame border + pan drag area.
        Rectangle()
            .strokeBorder(
                isCropEditing ? Color.accentColor : Color.white.opacity(0.8),
                style: StrokeStyle(
                    lineWidth: isCropEditing ? 2 : 1,
                    dash: isCropEditing ? [] : [5, 4]
                )
            )
            .contentShape(Rectangle())
            .frame(width: cropBox.width, height: cropBox.height)
            .position(x: cropBox.midX, y: cropBox.midY)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let start = dragStartCrop ?? draftFraming.crop
                        if dragStartCrop == nil {
                            dragStartCrop = start
                        }
                        let dx = value.translation.width / max(imageRect.width, 1)
                        let dy = value.translation.height / max(imageRect.height, 1)
                        var updated = start
                        updated.x = min(max(start.x + dx, 0.0), 1.0 - start.width)
                        updated.y = min(max(start.y + dy, 0.0), 1.0 - start.height)
                        draftFraming.crop = updated
                    }
                    .onEnded { _ in
                        dragStartCrop = nil
                        onCommitFraming(draftFraming)
                    }
            )

        if isCropEditing {
            cornerHandle(.topLeft, cropBox: cropBox, imageRect: imageRect)
            cornerHandle(.topRight, cropBox: cropBox, imageRect: imageRect)
            cornerHandle(.bottomLeft, cropBox: cropBox, imageRect: imageRect)
            cornerHandle(.bottomRight, cropBox: cropBox, imageRect: imageRect)
        }
    }

    @ViewBuilder
    private func guideOverlay(in cropBox: CGRect) -> some View {
        switch guide {
        case .saddleSilhouette:
            SaddleSilhouetteGuide()
                .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                .frame(width: cropBox.width, height: cropBox.height)
                .position(x: cropBox.midX, y: cropBox.midY)
        case .thirds:
            Path { path in
                for i in 1...2 {
                    let x = cropBox.minX + cropBox.width * CGFloat(i) / 3.0
                    path.move(to: CGPoint(x: x, y: cropBox.minY))
                    path.addLine(to: CGPoint(x: x, y: cropBox.maxY))

                    let y = cropBox.minY + cropBox.height * CGFloat(i) / 3.0
                    path.move(to: CGPoint(x: cropBox.minX, y: y))
                    path.addLine(to: CGPoint(x: cropBox.maxX, y: y))
                }
            }
            .stroke(Color.white.opacity(0.35), lineWidth: 1)
        case .none:
            EmptyView()
        }
    }

    private func cornerHandle(
        _ corner: CropCorner,
        cropBox: CGRect,
        imageRect: CGRect
    ) -> some View {
        let point: CGPoint
        switch corner {
        case .topLeft: point = CGPoint(x: cropBox.minX, y: cropBox.minY)
        case .topRight: point = CGPoint(x: cropBox.maxX, y: cropBox.minY)
        case .bottomLeft: point = CGPoint(x: cropBox.minX, y: cropBox.maxY)
        case .bottomRight: point = CGPoint(x: cropBox.maxX, y: cropBox.maxY)
        }

        return Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
            .frame(width: 12, height: 12)
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let start = dragStartCrop ?? draftFraming.crop
                        if dragStartCrop == nil {
                            dragStartCrop = start
                        }
                        draftFraming.crop = resizedAspectLockedCrop(
                            from: start,
                            corner: corner,
                            translation: value.translation,
                            imageRect: imageRect
                        )
                    }
                    .onEnded { _ in
                        dragStartCrop = nil
                        onCommitFraming(draftFraming)
                    }
            )
    }

    private func resizedAspectLockedCrop(
        from start: NormalizedRect,
        corner: CropCorner,
        translation: CGSize,
        imageRect: CGRect
    ) -> NormalizedRect {
        let dx = translation.width / max(imageRect.width, 1)
        let dy = translation.height / max(imageRect.height, 1)
        let imgW = max(orientedSize.width, 1)
        let imgH = max(orientedSize.height, 1)
        let targetRatio = AspectRatio.fourByFive.numericRatio

        // Normalized height = normalizedWidth * imgW / (targetRatio * imgH)
        let heightPerWidth = imgW / (targetRatio * imgH)

        let anchorX: Double
        let anchorY: Double
        let rawWidth: Double
        let rawHeightFromY: Double

        switch corner {
        case .topLeft:
            anchorX = start.x + start.width
            anchorY = start.y + start.height
            rawWidth = start.width - dx
            rawHeightFromY = start.height - dy
        case .topRight:
            anchorX = start.x
            anchorY = start.y + start.height
            rawWidth = start.width + dx
            rawHeightFromY = start.height - dy
        case .bottomLeft:
            anchorX = start.x + start.width
            anchorY = start.y
            rawWidth = start.width - dx
            rawHeightFromY = start.height + dy
        case .bottomRight:
            anchorX = start.x
            anchorY = start.y
            rawWidth = start.width + dx
            rawHeightFromY = start.height + dy
        }

        let candidateW = max(rawWidth, rawHeightFromY / heightPerWidth)
        let maxAvailW: Double
        switch corner {
        case .topLeft, .bottomLeft: maxAvailW = anchorX
        case .topRight, .bottomRight: maxAvailW = 1.0 - anchorX
        }
        let maxAvailH: Double
        switch corner {
        case .topLeft, .topRight: maxAvailH = anchorY
        case .bottomLeft, .bottomRight: maxAvailH = 1.0 - anchorY
        }

        let maxWByBounds = min(maxAvailW, maxAvailH / heightPerWidth)
        let minW = max(0.10, 0.10 / heightPerWidth)
        let finalW = min(max(candidateW, min(minW, maxWByBounds)), maxWByBounds)
        let finalH = finalW * heightPerWidth

        let finalX: Double
        let finalY: Double
        switch corner {
        case .topLeft:
            finalX = anchorX - finalW
            finalY = anchorY - finalH
        case .topRight:
            finalX = anchorX
            finalY = anchorY - finalH
        case .bottomLeft:
            finalX = anchorX - finalW
            finalY = anchorY
        case .bottomRight:
            finalX = anchorX
            finalY = anchorY
        }

        return NormalizedRect(x: finalX, y: finalY, width: finalW, height: finalH).clamped()
    }

    private func fittedImageRect(in containerSize: CGSize) -> CGRect {
        let imgW = max(orientedSize.width, 1)
        let imgH = max(orientedSize.height, 1)
        let scale = min(containerSize.width / imgW, containerSize.height / imgH)
        let width = imgW * scale
        let height = imgH * scale
        return CGRect(
            x: (containerSize.width - width) / 2.0,
            y: (containerSize.height - height) / 2.0,
            width: width,
            height: height
        )
    }

    private var framingControlsBar: some View {
        HStack(spacing: 12) {
            Button {
                onToggleCropEditing()
            } label: {
                Label("Crop (C)", systemImage: "crop")
            }
            .buttonStyle(.bordered)
            .tint(isCropEditing ? .accentColor : .secondary)
            .fixedSize()

            Button {
                onCycleGuide()
            } label: {
                Label("Guide: \(guide.displayLabel) (G)", systemImage: "viewfinder")
            }
            .buttonStyle(.bordered)
            .fixedSize()

            Text(verbatim: "4:5")
                .font(.caption.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary, in: Capsule())
                .foregroundStyle(.secondary)
                .fixedSize()
                .help("Aspect ratio is locked to 4:5 across the archive.")

            HStack(spacing: 6) {
                Text("Straighten")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Slider(
                    value: Binding(
                        get: { draftFraming.rotationDegrees },
                        set: { newValue in
                            draftFraming.rotationDegrees = newValue
                        }
                    ),
                    in: -15...15,
                    onEditingChanged: { editing in
                        if !editing {
                            onCommitFraming(draftFraming)
                        }
                    }
                )
                .frame(width: 130)
                Text(verbatim: String(format: "%.1f°", draftFraming.rotationDegrees))
                    .font(.caption.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
                    .fixedSize()
            }
            .fixedSize()

            Spacer(minLength: 8)

            Button("Reset (R)") {
                onResetFraming()
            }
            .buttonStyle(.bordered)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
