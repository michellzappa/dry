import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

// Catalog filtering, faceted counts, and sorting.
extension CatalogView {
    func applyRequestedOriginFilter() {
        guard let brand = requestedOriginFilter else { return }
        selectedBagOrigin = brand
        focusFilter = .live
        showDuplicatesOnly = false
        requestedOriginFilter = nil
    }

    func buildEffectiveTagsByID() -> [UUID: EffectiveSpecimenTags] {
        var map: [UUID: EffectiveSpecimenTags] = [:]
        map.reserveCapacity(specimens.count)
        for specimen in specimens {
            map[specimen.id] = service.effectiveTags(for: specimen)
        }
        return map
    }

    enum FilterAxis {
        case focus
        case neighborhood
        case bagOrigin
        case bagColor
        case bikeBrand
        case integrity
        case bikeState
        case saddleFacing
        case timeOfDay
        case cameraProfile
    }

    func countedOptions<S: Sequence>(
        from rawValues: S,
        selectedID: String = "",
        labelForID: (String) -> String
    ) -> [CountedFilterOption] where S.Element == String {
        var counts: [String: Int] = [:]
        for value in rawValues where !value.isEmpty {
            counts[value, default: 0] += 1
        }
        if !selectedID.isEmpty,
           selectedID != Self.unassignedToken,
           counts[selectedID] == nil {
            counts[selectedID] = 0
        }
        return counts.map { id, count in
            CountedFilterOption(id: id, label: labelForID(id), count: count)
        }.sorted { lhs, rhs in
            if lhs.count != rhs.count {
                return lhs.count > rhs.count
            }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
    }

    func matchesSpecimen(
        _ specimen: Specimen,
        tags: EffectiveSpecimenTags,
        query: String,
        excluding: FilterAxis? = nil
    ) -> Bool {
        if excluding != .focus {
            switch focusFilter {
            case .live:
                guard specimen.status != .archived else { return false }
            case .needsOrigin:
                guard specimen.status != .archived else { return false }
                let missingHumanOrigin = (specimen.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let unconfirmedAuto = service.autoAcceptedBagOriginIDs.contains(specimen.id)
                guard missingHumanOrigin || unconfirmedAuto else { return false }
            case .modelGuesses:
                guard specimen.status != .archived else { return false }
                guard tags.bagOriginSource == .model || tags.bikeBrandSource == .model else {
                    return false
                }
            case .verified:
                guard specimen.status != .archived else { return false }
                guard tags.bagOriginSource == .human || tags.bikeBrandSource == .human else {
                    return false
                }
            case .excluded:
                guard specimen.status == .archived else { return false }
            }
        }

        if excluding != .neighborhood && !selectedNeighborhood.isEmpty && specimen.displayNeighborhood != selectedNeighborhood {
            return false
        }

        if excluding != .bikeBrand {
            if selectedBikeBrand == Self.unassignedToken {
                if tags.bikeBrand != nil { return false }
            } else if !selectedBikeBrand.isEmpty && tags.bikeBrand != selectedBikeBrand {
                return false
            }
        }

        if excluding != .bagOrigin {
            if selectedBagOrigin == Self.unassignedToken {
                if tags.bagOrigin != nil { return false }
            } else if !selectedBagOrigin.isEmpty && tags.bagOrigin != selectedBagOrigin {
                return false
            }
        }

        if excluding != .bagColor {
            if selectedBagColor == Self.unassignedToken {
                if tags.bagColor != nil { return false }
            } else if !selectedBagColor.isEmpty && tags.bagColor != selectedBagColor {
                return false
            }
        }

        if excluding != .integrity, let selectedIntegrity, specimen.integrity != selectedIntegrity {
            return false
        }
        if excluding != .bikeState, let selectedBikeState, specimen.bikeState != selectedBikeState {
            return false
        }
        if excluding != .saddleFacing, let selectedSaddleFacing {
            let effectiveFacing = tags.saddleFacing ?? specimen.saddleFacing?.rawValue
            if effectiveFacing != selectedSaddleFacing.rawValue { return false }
        }
        if excluding != .timeOfDay, let selectedTimeOfDay, specimen.timeOfDayBucket != selectedTimeOfDay {
            return false
        }
        if excluding != .cameraProfile, let selectedCameraProfile, specimen.heroCapture?.cameraProfile != selectedCameraProfile {
            return false
        }
        if onlyLowResolution {
            let low = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx)?.belowResolutionFloor ?? false
            if !low { return false }
        }
        if onlyMissingFromPhotos && !specimen.hasMissingHero {
            return false
        }
        if onlyHasOCR && tags.ocrTokens.isEmpty {
            return false
        }

        if !query.isEmpty {
            let originLabel = service.taxonomy.label(for: tags.bagOrigin, in: service.taxonomy.bagOrigin)
            let colorLabel = service.taxonomy.label(for: tags.bagColor, in: service.taxonomy.bagColor)
            let brandLabel = service.taxonomy.label(for: tags.bikeBrand, in: service.taxonomy.bikeBrand)
            let parts: [String?] = [
                specimen.slug,
                specimen.displayNeighborhood,
                tags.bikeBrand,
                brandLabel,
                tags.bagOrigin,
                originLabel,
                specimen.bagType,
                tags.bagColor,
                colorLabel,
                specimen.notes
            ] + tags.ocrTokens.map(Optional.some)

            let haystack = parts
                .compactMap { $0?.lowercased() }
                .joined(separator: " ")

            if !haystack.contains(query) {
                return false
            }
        }

        return true
    }

    func facetPool(
        excluding axis: FilterAxis,
        tagsByID: [UUID: EffectiveSpecimenTags],
        query: String
    ) -> [Specimen] {
        specimens.filter { specimen in
            let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
            return matchesSpecimen(specimen, tags: tags, query: query, excluding: axis)
        }
    }

    func focusCount(
        for focus: CatalogFocusFilter,
        in pool: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> Int {
        pool.reduce(into: 0) { count, specimen in
            let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
            let matches: Bool
            switch focus {
            case .live:
                matches = specimen.status != .archived
            case .needsOrigin:
                let missingHumanOrigin = (specimen.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let unconfirmedAuto = service.autoAcceptedBagOriginIDs.contains(specimen.id)
                matches = specimen.status != .archived && (missingHumanOrigin || unconfirmedAuto)
            case .modelGuesses:
                matches = specimen.status != .archived && (tags.bagOriginSource == .model || tags.bikeBrandSource == .model)
            case .verified:
                matches = specimen.status != .archived && (tags.bagOriginSource == .human || tags.bikeBrandSource == .human)
            case .excluded:
                matches = specimen.status == .archived
            }
            if matches { count += 1 }
        }
    }

    func availableOrigins(
        in pool: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> [CountedFilterOption] {
        countedOptions(
            from: pool.compactMap { tagsByID[$0.id]?.bagOrigin },
            selectedID: selectedBagOrigin
        ) { id in
            service.taxonomy.label(for: id, in: service.taxonomy.bagOrigin) ?? id
        }
    }

    func availableColors(
        in pool: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> [CountedFilterOption] {
        countedOptions(
            from: pool.compactMap { tagsByID[$0.id]?.bagColor },
            selectedID: selectedBagColor
        ) { id in
            service.taxonomy.label(for: id, in: service.taxonomy.bagColor) ?? id
        }
    }

    func availableBrands(
        in pool: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> [CountedFilterOption] {
        countedOptions(
            from: pool.compactMap { tagsByID[$0.id]?.bikeBrand },
            selectedID: selectedBikeBrand
        ) { id in
            service.taxonomy.label(for: id, in: service.taxonomy.bikeBrand) ?? id
        }
    }

    func availableNeighborhoodOptions(in pool: [Specimen]) -> [CountedFilterOption] {
        countedOptions(
            from: pool.map(\.displayNeighborhood),
            selectedID: selectedNeighborhood
        ) { $0 }
    }

    func filterAndSortSpecimens(
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> [Specimen] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = specimens.filter { specimen in
            let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
            return matchesSpecimen(specimen, tags: tags, query: query, excluding: nil)
        }

        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .newest:
                return lhs.capturedAt > rhs.capturedAt
            case .oldest:
                return lhs.capturedAt < rhs.capturedAt
            case .lowConfidence:
                let lc = confidenceSortKey(for: lhs, tags: tagsByID[lhs.id])
                let rc = confidenceSortKey(for: rhs, tags: tagsByID[rhs.id])
                return lc == rc ? lhs.capturedAt > rhs.capturedAt : lc < rc
            case .neighborhood:
                let ln = lhs.displayNeighborhood
                let rn = rhs.displayNeighborhood
                return ln == rn ? lhs.capturedAt > rhs.capturedAt : ln < rn
            }
        }
    }

    func confidenceSortKey(for specimen: Specimen, tags: EffectiveSpecimenTags?) -> Double {
        if tags?.bagOriginSource == .human {
            return 2.0
        }
        return service.bagMLPredictions[specimen.id]?.topCandidates.first?.confidence ?? -1.0
    }
}
