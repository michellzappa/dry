import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

// Catalog selection, keyboard handling, and bulk-edit helpers.
extension CatalogView {
    func handleTileTap(_ specimen: Specimen, in filtered: [Specimen]) {
        isGridFocused = true
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags

        if flags.contains(.shift),
           let anchor = anchorSelectionID,
           let aIdx = filtered.firstIndex(where: { $0.id == anchor }),
           let bIdx = filtered.firstIndex(where: { $0.id == specimen.id }) {
            let low = min(aIdx, bIdx)
            let high = max(aIdx, bIdx)
            let rangeIDs = Set(filtered[low...high].map(\.id))
            if flags.contains(.command) {
                selectedIDs.formUnion(rangeIDs)
            } else {
                selectedIDs = rangeIDs
            }
            return
        }

        if flags.contains(.command) {
            if selectedIDs.contains(specimen.id) {
                selectedIDs.remove(specimen.id)
            } else {
                selectedIDs.insert(specimen.id)
            }
            anchorSelectionID = specimen.id
            return
        }

        selectedIDs = [specimen.id]
        anchorSelectionID = specimen.id
    }

    func handleTileRightClick(_ specimen: Specimen) {
        isGridFocused = true
        let updated = CatalogSelectionBehavior.selectionAfterRightClick(
            on: specimen.id,
            currentSelection: selectedIDs,
            currentAnchor: anchorSelectionID
        )
        selectedIDs = updated.selectedIDs
        anchorSelectionID = updated.anchorID
    }

    func handleGridKeyPress(_ press: KeyPress, filtered: [Specimen]) -> KeyPress.Result {
        guard !isSearchFocused else { return .ignored }

        if press.modifiers.contains(.command) && press.characters.lowercased() == "a" {
            selectedIDs = Set(filtered.map(\.id))
            anchorSelectionID = filtered.first?.id
            return .handled
        }

        guard press.modifiers.isEmpty else { return .ignored }

        switch press.key {
        case .space, .return:
            if let target = activeSelection(in: filtered) ?? filtered.first {
                inspectedSpecimenID = target.id
                return .handled
            }
        case .delete, .deleteForward:
            let targets = selectedSpecimens(in: filtered)
            if !targets.isEmpty {
                service.setStatus(.archived, for: targets)
                selectedIDs.subtract(targets.map(\.id))
                return .handled
            }
        case .escape:
            if !selectedIDs.isEmpty {
                selectedIDs.removeAll()
                anchorSelectionID = nil
                return .handled
            }
        default:
            break
        }

        return .ignored
    }

    func selectedSpecimens(in filtered: [Specimen]) -> [Specimen] {
        filtered.filter { selectedIDs.contains($0.id) }
    }

    func activeSelection(in filtered: [Specimen]) -> Specimen? {
        if let anchor = anchorSelectionID,
           selectedIDs.contains(anchor),
           let match = filtered.first(where: { $0.id == anchor }) {
            return match
        }
        return filtered.first(where: { selectedIDs.contains($0.id) })
    }

    func contextTargets(for specimen: Specimen, in filtered: [Specimen]) -> [Specimen] {
        if selectedIDs.contains(specimen.id) {
            let selected = selectedSpecimens(in: filtered)
            if !selected.isEmpty {
                return selected
            }
        }
        return [specimen]
    }

    func countConfirmable(
        in list: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags],
        fields: ConfirmMLFields
    ) -> Int {
        var count = 0
        for specimen in list {
            guard let tags = tagsByID[specimen.id] else { continue }
            let hitOrigin = fields.contains(.bagOrigin) && tags.bagOriginSource == .model && tags.bagOrigin != nil
            let hitColor = fields.contains(.bagColor) && tags.bagColorSource == .model && tags.bagColor != nil
            let hitBrand = fields.contains(.bikeBrand) && tags.bikeBrandSource == .model && tags.bikeBrand != nil
            if hitOrigin || hitColor || hitBrand {
                count += 1
            }
        }
        return count
    }

    func confirmScopeSummary(for fields: ConfirmMLFields) -> String {
        var names: [String] = []
        if fields.contains(.bagOrigin) { names.append("bag origin") }
        if fields.contains(.bagColor) { names.append("bag color") }
        if fields.contains(.bikeBrand) { names.append("bike brand") }
        return names.isEmpty ? "all" : names.joined(separator: ", ")
    }

    func pinColor(for specimen: Specimen) -> Color {
        switch specimen.status {
        case .curated: return .green
        case .inbox: return .blue
        case .archived: return .gray
        }
    }

    @ViewBuilder
    func bikeStateAndFacingMenus(for targets: [Specimen]) -> some View {
        Menu("Bike State") {
            ForEach(BikeState.allCases, id: \.self) { state in
                Button(state.displayLabel) {
                    service.setBikeState(state, for: targets)
                }
            }
            Divider()
            Button("Clear Bike State") {
                service.setBikeState(nil, for: targets)
            }
        }

        Menu("Facing (Book)") {
            ForEach(SaddleFacing.allCases, id: \.self) { facing in
                Button(facing.displayLabel) {
                    service.setSaddleFacing(facing, for: targets)
                }
            }
            Divider()
            Button("Clear Facing") {
                service.setSaddleFacing(nil, for: targets)
            }
        }
    }

    func resetFilters() {
        focusFilter = .live
        showDuplicatesOnly = false
        selectedNeighborhood = ""
        selectedBikeBrand = ""
        selectedBagOrigin = ""
        selectedBagColor = ""
        selectedTimeOfDay = nil
        selectedBikeState = nil
        selectedSaddleFacing = nil
        selectedIntegrity = nil
        selectedCameraProfile = nil
        onlyLowResolution = false
        onlyMissingFromPhotos = false
        onlyHasOCR = false
        searchText = ""
        selectedIDs.removeAll()
        anchorSelectionID = nil
    }
}
