import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

struct CatalogTileView: View, Equatable {
    let specimenID: UUID
    let isSelected: Bool
    let meta: CatalogTileMeta
    let imageLoader: PhotoImageLoader
    let allowNetworkDownload: Bool
    let onInspect: () -> Void

    @State var croppedPreview: CGImage?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.specimenID == rhs.specimenID
            && lhs.isSelected == rhs.isSelected
            && lhs.meta == rhs.meta
    }

    var body: some View {
        let thumbEdge = PhotoImageLoader.gridThumbnailLongEdge
        let displayedImage = croppedPreview ?? (
            meta.heroLocalID.isEmpty
                ? nil
                : imageLoader.cachedCroppedImage(
                    localIdentifier: meta.heroLocalID,
                    crop: meta.crop,
                    targetLongEdge: thumbEdge
                )
        )
        let cropTaskKey = "\(specimenID)#\(meta.heroLocalID)#\(meta.crop.x)#\(meta.crop.y)#\(meta.crop.width)#\(meta.crop.height)"

        VStack(alignment: .leading, spacing: 6) {
            Color.black.opacity(0.08)
                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                .overlay {
                    if let displayedImage {
                        Image(decorative: displayedImage, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .rotationEffect(.degrees(meta.rotationDegrees))
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topLeading) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if meta.lowRes || meta.hasMissingHero {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Button(action: onInspect) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(.black.opacity(0.6), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help("Inspect & Crop (Space)")
                }

            HStack(spacing: 6) {
                Text(verbatim: meta.displayNeighborhood)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if meta.isArchived {
                    Text("Excluded")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .fixedSize()
                }
            }

            Text(verbatim: meta.capturedDateText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 3) {
                tileVariableRow(
                    name: "Bag",
                    value: meta.bagLabel,
                    isHuman: meta.bagIsHuman,
                    confidence: meta.bagConfidence,
                    isBelowThreshold: meta.bagBelowThreshold,
                    emptyPlaceholder: meta.emptyPlaceholder
                )
                tileVariableRow(
                    name: "Color",
                    value: meta.colorLabel,
                    isHuman: meta.colorIsHuman,
                    confidence: meta.colorConfidence,
                    swatchHex: meta.dominantColorHex
                )
                tileVariableRow(
                    name: "Bike",
                    value: meta.bikeLabel,
                    isHuman: meta.bikeIsHuman,
                    confidence: meta.bikeConfidence,
                    isBelowThreshold: meta.bikeBelowThreshold
                )
                tileVariableRow(
                    name: "Face",
                    value: meta.facingLabel,
                    isHuman: meta.facingIsHuman,
                    confidence: meta.facingConfidence,
                    isBelowThreshold: meta.facingBelowThreshold
                )
                tileVariableRow(
                    name: "State",
                    value: meta.bikeStateLabel,
                    isHuman: meta.bikeStateLabel != nil,
                    confidence: nil
                )
                if let integrity = meta.integrityLabel {
                    tileVariableRow(
                        name: "Cond",
                        value: integrity,
                        isHuman: true,
                        confidence: nil
                    )
                }
                if let scale = meta.scaleText {
                    tileVariableRow(
                        name: "Scale",
                        value: scale,
                        isHuman: false,
                        confidence: nil
                    )
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .task(id: cropTaskKey) {
            guard !meta.heroLocalID.isEmpty else {
                croppedPreview = nil
                return
            }
            if let cached = imageLoader.cachedCroppedImage(
                localIdentifier: meta.heroLocalID,
                crop: meta.crop,
                targetLongEdge: thumbEdge
            ) {
                croppedPreview = cached
                return
            }
            croppedPreview = await imageLoader.loadCroppedThumbnail(
                localIdentifier: meta.heroLocalID,
                crop: meta.crop,
                targetLongEdge: thumbEdge,
                allowNetworkAccess: allowNetworkDownload
            )
        }
    }

    func tileVariableRow(
        name: String,
        value: String?,
        isHuman: Bool,
        confidence: Double?,
        isBelowThreshold: Bool = false,
        swatchHex: String? = nil,
        emptyPlaceholder: String = "Unset"
    ) -> some View {
        HStack(spacing: 4) {
            Text(name)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .leading)

            if let swatch = Color.dryFromHex(swatchHex) {
                Circle()
                    .fill(swatch)
                    .frame(width: 7, height: 7)
                    .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
            }

            Text(verbatim: value ?? emptyPlaceholder)
                .font(.caption2.weight(value != nil ? .medium : .regular))
                .foregroundStyle(value != nil ? .primary : .tertiary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if isHuman {
                Text("✓")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.green)
                    .fixedSize()
            } else if let confidence {
                let color: Color = isBelowThreshold ? .orange : BagMLConfidenceStyle.tintColor(for: confidence)
                Text(verbatim: BagMLConfidenceStyle.percentText(for: confidence))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(color)
                    .fixedSize()
            } else if value != nil {
                Text("ML")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }
}
