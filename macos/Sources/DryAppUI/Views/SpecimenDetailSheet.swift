import AppKit
import CoreGraphics
import DryCore
import SwiftUI

enum DetailCanvasMode: String, CaseIterable, Sendable {
    case inspect = "Inspect"
    case crop = "Crop"
}

enum InspectZoomMode: String, CaseIterable, Sendable {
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

    @State var currentSpecimenID: UUID
    @State var canvasMode: DetailCanvasMode = .inspect
    @State var zoomMode: InspectZoomMode = .saddleCrop
    @State var zoomScale: CGFloat = 1.0
    @State var gestureStartScale: CGFloat?
    @State var panOffset: CGSize = .zero
    @State var dragStartOffset: CGSize?

    @State var sourceImage: CGImage?
    @State var loadedHeroID: String?
    @State var loadedEdgePx: Int = 0
    @State var croppedImage: CGImage?
    @State var isLoading: Bool = false
    @State var isHDLoaded: Bool = false

    @State var isCropEditing: Bool = true
    @State var guide: FramingGuide = .saddleSilhouette
    @State var showDetailsGroup: Bool = false

    @FocusState var isTextInputFocused: Bool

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

    var currentSpecimen: Specimen? {
        queue.first(where: { $0.id == currentSpecimenID })
            ?? specimens.first(where: { $0.id == currentSpecimenID })
    }

    var queueIndex: Int? {
        queue.firstIndex(where: { $0.id == currentSpecimenID })
    }

    var targetLoadEdge: Int {
        (canvasMode == .crop || isHDLoaded) ? 1600 : PhotoImageLoader.appThumbnailLongEdge
    }

    var displayedInspectImage: CGImage? {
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

    func imageLoadTaskKey(for specimen: Specimen) -> String {
        let heroID = specimen.heroCapture?.localIdentifier ?? "none"
        return "\(specimen.id.uuidString)#\(heroID)#\(targetLoadEdge)#\(specimen.cropX)#\(specimen.cropY)#\(specimen.cropWidth)#\(specimen.cropHeight)#\(specimen.rotationDegrees)"
    }
}
