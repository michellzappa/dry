import AppKit
import CoreGraphics
import DryCore
import SwiftUI

// Inspector tag panel: confidence cards for origin, color and brand, state and facing, and details.
extension SpecimenDetailSheet {
    func inspectorSidebar(for specimen: Specimen) -> some View {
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

    func variableConfidenceHeader(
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

    func bagOriginCard(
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

    func bagColorCard(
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

    func bikeBrandCard(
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

    func parkedFacingCard(for specimen: Specimen) -> some View {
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

    func detailsSection(for specimen: Specimen) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TaxonomyFieldView(
                title: "Bag Type",
                options: service.taxonomy.mergedOptions(
                    base: service.taxonomy.bagType,
                    customValues: specimens.compactMap(\.bagType)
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
}
