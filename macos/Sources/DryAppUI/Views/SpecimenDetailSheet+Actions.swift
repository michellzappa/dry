import AppKit
import CoreGraphics
import DryCore
import SwiftUI

// Inspector keyboard handling, queue navigation, and image loading.
extension SpecimenDetailSheet {
    func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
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

    func setZoomScale(_ scale: CGFloat) {
        withAnimation(.easeOut(duration: 0.14)) {
            zoomScale = min(max(scale, 1.0), 6.0)
            if zoomScale <= 1.01 {
                panOffset = .zero
                dragStartOffset = nil
            }
        }
    }

    func moveSelection(delta: Int) {
        guard let idx = queueIndex else { return }
        let target = idx + delta
        guard target >= 0 && target < queue.count else { return }
        currentSpecimenID = queue[target].id
    }

    func confirmAndAdvance(_ specimen: Specimen) {
        let nextID = queueIndex.flatMap { $0 + 1 < queue.count ? queue[$0 + 1].id : nil }
        service.confirmModelTags(for: [specimen], fields: .all)
        if let nextID {
            currentSpecimenID = nextID
        } else {
            onClose()
        }
    }

    func excludeAndAdvance(_ specimen: Specimen) {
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

    func prefetchNeighborThumbnails(around id: UUID) {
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

    func seedCachedThumbnailIfAvailable(for specimen: Specimen) {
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

    func loadAndRenderImages(for specimen: Specimen) async {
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

    func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }

    static func aspectFitSize(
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

    static func clampedPan(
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
