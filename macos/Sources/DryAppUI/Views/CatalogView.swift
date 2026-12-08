import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

/// Display modes available inside Catalog.
public enum CatalogDisplayMode: String, CaseIterable, Sendable {
    case grid
    case map

    public var displayLabel: String {
        switch self {
        case .grid: return "Grid"
        case .map: return "Map"
        }
    }
}

/// Primary Centaur review focus filter over the archive.
public enum CatalogFocusFilter: String, CaseIterable, Sendable {
    case live
    case needsOrigin
    case modelGuesses
    case verified
    case excluded

    public var displayLabel: String {
        switch self {
        case .live: return "All Live"
        case .needsOrigin: return "Needs Brand"
        case .modelGuesses: return "Model Guesses"
        case .verified: return "Hand-Verified"
        case .excluded: return "Excluded"
        }
    }
}

/// Sort order for Catalog browsing.
public enum CatalogSortOrder: String, CaseIterable, Sendable {
    case newest
    case oldest
    case lowConfidence
    case neighborhood

    public var displayLabel: String {
        switch self {
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .lowConfidence: return "Low Confidence"
        case .neighborhood: return "Neighborhood"
        }
    }
}

private struct CatalogDetailSelection: Identifiable, Equatable {
    let id: UUID
}

/// Selection rules shared between interactive gestures and unit tests.
public enum CatalogSelectionBehavior {
    public static func selectionAfterRightClick(
        on specimenID: UUID,
        currentSelection: Set<UUID>,
        currentAnchor: UUID?
    ) -> (selectedIDs: Set<UUID>, anchorID: UUID) {
        if currentSelection.contains(specimenID) {
            return (currentSelection, currentAnchor ?? specimenID)
        }
        return ([specimenID], specimenID)
    }
}

/// Single-screen Centaur workspace for scanning, filtering, batch correcting, and inspecting specimens.
public struct CatalogView: View {
    private static let unassignedToken = "__unassigned__"

    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    @Binding public var requestedOriginFilter: String?

    @State private var displayMode: CatalogDisplayMode = .grid
    @State private var sortOrder: CatalogSortOrder = .newest
    @State private var focusFilter: CatalogFocusFilter = .live
    @State private var selectedNeighborhood: String = ""
    @State private var selectedBikeBrand: String = ""
    @State private var selectedBagOrigin: String = ""
    @State private var selectedBagColor: String = ""
    @State private var selectedIntegrity: BagIntegrity?
    @State private var selectedBikeState: BikeState?
    @State private var selectedSaddleFacing: SaddleFacing?
    @State private var selectedTimeOfDay: TimeOfDayBucket?
    @State private var selectedCameraProfile: CameraProfile?
    @State private var onlyLowResolution: Bool = false
    @State private var onlyMissingFromPhotos: Bool = false
    @State private var onlyHasOCR: Bool = false
    @State private var searchText: String = ""

    @State private var selectedIDs: Set<UUID> = []
    @State private var anchorSelectionID: UUID?
    @State private var mapSelectedSpecimenID: UUID?
    @State private var inspectedSpecimenID: UUID?
    @State private var showFiltersPopover: Bool = false
    @State private var isConfirmingVisibleML: Bool = false

    @FocusState private var isSearchFocused: Bool
    @FocusState private var isGridFocused: Bool

    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.369, longitude: 4.889),
            span: MKCoordinateSpan(latitudeDelta: 0.036, longitudeDelta: 0.052)
        )
    )

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        requestedOriginFilter: Binding<String?> = .constant(nil)
    ) {
        self.service = service
        self.specimens = specimens
        self._requestedOriginFilter = requestedOriginFilter
    }

    private var originOptions: [TaxonomyOption] {
        service.taxonomy.mergedOptions(
            base: service.taxonomy.bagOrigin,
            customValues: service.customValues(for: \.bagOrigin)
        )
    }

    private var colorOptions: [TaxonomyOption] {
        service.taxonomy.mergedOptions(
            base: service.taxonomy.bagColor,
            customValues: service.customValues(for: \.bagColor)
        )
    }

    private var bikeBrandOptions: [TaxonomyOption] {
        service.taxonomy.mergedOptions(
            base: service.taxonomy.bikeBrand,
            customValues: service.customValues(for: \.bikeBrand)
        )
    }

    private var activeConfirmFields: ConfirmMLFields {
        let originActive = !selectedBagOrigin.isEmpty && selectedBagOrigin != Self.unassignedToken
        let colorActive = !selectedBagColor.isEmpty && selectedBagColor != Self.unassignedToken
        let brandActive = !selectedBikeBrand.isEmpty && selectedBikeBrand != Self.unassignedToken
        var fields: ConfirmMLFields = []
        if originActive { fields.insert(.bagOrigin) }
        if colorActive { fields.insert(.bagColor) }
        if brandActive { fields.insert(.bikeBrand) }
        return fields.isEmpty ? .all : fields
    }

    private var secondaryFilterCount: Int {
        (!selectedNeighborhood.isEmpty ? 1 : 0)
            + (!selectedBikeBrand.isEmpty ? 1 : 0)
            + (selectedTimeOfDay != nil ? 1 : 0)
            + (selectedBikeState != nil ? 1 : 0)
            + (selectedSaddleFacing != nil ? 1 : 0)
            + (selectedIntegrity != nil ? 1 : 0)
            + (selectedCameraProfile != nil ? 1 : 0)
            + (onlyLowResolution ? 1 : 0)
            + (onlyMissingFromPhotos ? 1 : 0)
            + (onlyHasOCR ? 1 : 0)
    }

    private var hasNonDefaultFilter: Bool {
        focusFilter != .live
            || !selectedBagOrigin.isEmpty
            || !selectedBagColor.isEmpty
            || secondaryFilterCount > 0
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        let tagsByID = buildEffectiveTagsByID()
        let filtered = filterAndSortSpecimens(tagsByID: tagsByID)
        let selected = selectedSpecimens(in: filtered)
        let confirmFields = activeConfirmFields
        let confirmableVisibleCount = countConfirmable(
            in: filtered,
            tagsByID: tagsByID,
            fields: confirmFields
        )

        VStack(spacing: 0) {
            filterToolbar(
                filtered: filtered,
                tagsByID: tagsByID,
                confirmableVisibleCount: confirmableVisibleCount
            )
            Divider()

            if filtered.isEmpty {
                ContentUnavailableView(
                    "No Matching Bikes",
                    systemImage: "photo.stack",
                    description: Text("Adjust filters or run Sync to import photos from \(service.albumTitle).")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch displayMode {
                case .grid:
                    gridView(filtered: filtered, tagsByID: tagsByID)
                case .map:
                    mapView(filtered: filtered, tagsByID: tagsByID)
                }

                if displayMode == .grid && !selected.isEmpty {
                    Divider()
                    correctionBar(selected: selected, filtered: filtered, tagsByID: tagsByID)
                }
            }
        }
        .onAppear {
            applyRequestedOriginFilter()
        }
        .onChange(of: requestedOriginFilter) { _, _ in
            applyRequestedOriginFilter()
        }
        .sheet(
            item: Binding<CatalogDetailSelection?>(
                get: { inspectedSpecimenID.map(CatalogDetailSelection.init(id:)) },
                set: { inspectedSpecimenID = $0?.id }
            )
        ) { selection in
            SpecimenDetailSheet(
                service: service,
                specimens: specimens,
                queue: filtered,
                originOptions: originOptions,
                colorOptions: colorOptions,
                bikeBrandOptions: bikeBrandOptions,
                initialSpecimenID: selection.id,
                onClose: {
                    inspectedSpecimenID = nil
                }
            )
        }
        .confirmationDialog(
            "Confirm ML tags on \(confirmableVisibleCount) filtered bikes?",
            isPresented: $isConfirmingVisibleML
        ) {
            Button("Confirm \(confirmableVisibleCount)") {
                service.confirmModelTags(for: filtered, fields: confirmFields)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Promotes \(confirmScopeSummary(for: confirmFields)) guesses to hand-verified training tags. Undo restores all of them.")
        }
    }

    private func applyRequestedOriginFilter() {
        guard let brand = requestedOriginFilter else { return }
        selectedBagOrigin = brand
        focusFilter = .live
        requestedOriginFilter = nil
    }

    private func buildEffectiveTagsByID() -> [UUID: EffectiveSpecimenTags] {
        var map: [UUID: EffectiveSpecimenTags] = [:]
        map.reserveCapacity(specimens.count)
        for specimen in specimens {
            map[specimen.id] = service.effectiveTags(for: specimen)
        }
        return map
    }

    private enum FilterAxis {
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

    private struct CountedFilterOption: Identifiable, Hashable {
        let id: String
        let label: String
        let count: Int
    }

    private func countedOptions<S: Sequence>(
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

    private func matchesSpecimen(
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
        if excluding != .saddleFacing, let selectedSaddleFacing, specimen.saddleFacing != selectedSaddleFacing {
            return false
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

    private func facetPool(
        excluding axis: FilterAxis,
        tagsByID: [UUID: EffectiveSpecimenTags],
        query: String
    ) -> [Specimen] {
        specimens.filter { specimen in
            let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
            return matchesSpecimen(specimen, tags: tags, query: query, excluding: axis)
        }
    }

    private func focusCount(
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

    private func availableOrigins(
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

    private func availableColors(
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

    private func availableBrands(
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

    private func availableNeighborhoodOptions(in pool: [Specimen]) -> [CountedFilterOption] {
        countedOptions(
            from: pool.map(\.displayNeighborhood),
            selectedID: selectedNeighborhood
        ) { $0 }
    }

    private func filterAndSortSpecimens(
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

    private func confidenceSortKey(for specimen: Specimen, tags: EffectiveSpecimenTags?) -> Double {
        if tags?.bagOriginSource == .human {
            return 2.0
        }
        return service.bagMLPredictions[specimen.id]?.topCandidates.first?.confidence ?? -1.0
    }

    private func filterToolbar(
        filtered: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags],
        confirmableVisibleCount: Int
    ) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let focusPool = facetPool(excluding: .focus, tagsByID: tagsByID, query: query)
        let originPool = facetPool(excluding: .bagOrigin, tagsByID: tagsByID, query: query)
        let colorPool = facetPool(excluding: .bagColor, tagsByID: tagsByID, query: query)
        let origins = availableOrigins(in: originPool, tagsByID: tagsByID)
        let colors = availableColors(in: colorPool, tagsByID: tagsByID)
        let unassignedOriginCount = originPool.filter { tagsByID[$0.id]?.bagOrigin == nil }.count
        let unassignedColorCount = colorPool.filter { tagsByID[$0.id]?.bagColor == nil }.count
        let explicitSubsetActive = focusFilter == .modelGuesses
            || !selectedBagOrigin.isEmpty
            || !selectedBagColor.isEmpty
            || !selectedBikeBrand.isEmpty
            || !query.isEmpty

        return HStack(spacing: 8) {
            Picker(selection: $displayMode) {
                ForEach(CatalogDisplayMode.allCases, id: \.self) { mode in
                    Text(mode.displayLabel).tag(mode)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Picker(selection: $focusFilter) {
                ForEach(CatalogFocusFilter.allCases, id: \.self) { focus in
                    Text(verbatim: "\(focus.displayLabel) (\(focusCount(for: focus, in: focusPool, tagsByID: tagsByID)))").tag(focus)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()

            Picker(selection: $selectedBagOrigin) {
                Text(verbatim: "All Origins (\(originPool.count))").tag("")
                Text(verbatim: "Unassigned Origin (\(unassignedOriginCount))").tag(Self.unassignedToken)
                Divider()
                ForEach(origins) { option in
                    Text(verbatim: "\(option.label) (\(option.count))").tag(option.id)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()

            Picker(selection: $selectedBagColor) {
                Text(verbatim: "All Colors (\(colorPool.count))").tag("")
                Text(verbatim: "Unassigned Color (\(unassignedColorCount))").tag(Self.unassignedToken)
                Divider()
                ForEach(colors) { option in
                    Text(verbatim: "\(option.label) (\(option.count))").tag(option.id)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()

            Picker(selection: $sortOrder) {
                ForEach(CatalogSortOrder.allCases, id: \.self) { order in
                    Text(verbatim: "Sort: \(order.displayLabel)").tag(order)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()

            TextField("Search tags, OCR, place...", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .focused($isSearchFocused)
                .frame(minWidth: 130, maxWidth: 210)

            Button {
                showFiltersPopover.toggle()
            } label: {
                Label(
                    secondaryFilterCount > 0 ? "Filters (\(secondaryFilterCount))" : "Filters",
                    systemImage: "line.3.horizontal.decrease.circle"
                )
            }
            .controlSize(.small)
            .fixedSize()
            .popover(isPresented: $showFiltersPopover) {
                secondaryFiltersPopover(tagsByID: tagsByID, query: query)
            }

            Button("Review 1-by-1") {
                if let target = activeSelection(in: filtered) ?? filtered.first {
                    inspectedSpecimenID = target.id
                }
            }
            .controlSize(.small)
            .disabled(filtered.isEmpty)
            .fixedSize()
            .help("Review filtered bikes one by one with per-variable confidence scores")

            Spacer(minLength: 8)

            if confirmableVisibleCount > 0 && explicitSubsetActive {
                Button("Confirm \(confirmableVisibleCount) ML") {
                    isConfirmingVisibleML = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
                .help("Mark visible model tags as hand-verified so the model trains on them")
            }

            Text(verbatim: "\(filtered.count) / \(specimens.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()

            if hasNonDefaultFilter {
                Button("Reset") {
                    resetFilters()
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func secondaryFiltersPopover(
        tagsByID: [UUID: EffectiveSpecimenTags],
        query: String
    ) -> some View {
        let neighborhoodPool = facetPool(excluding: .neighborhood, tagsByID: tagsByID, query: query)
        let brandPool = facetPool(excluding: .bikeBrand, tagsByID: tagsByID, query: query)
        let timePool = facetPool(excluding: .timeOfDay, tagsByID: tagsByID, query: query)
        let statePool = facetPool(excluding: .bikeState, tagsByID: tagsByID, query: query)
        let facingPool = facetPool(excluding: .saddleFacing, tagsByID: tagsByID, query: query)
        let integrityPool = facetPool(excluding: .integrity, tagsByID: tagsByID, query: query)
        let cameraPool = facetPool(excluding: .cameraProfile, tagsByID: tagsByID, query: query)
        let neighborhoods = availableNeighborhoodOptions(in: neighborhoodPool)
        let brands = availableBrands(in: brandPool, tagsByID: tagsByID)
        let unassignedBrandCount = brandPool.filter { tagsByID[$0.id]?.bikeBrand == nil }.count

        return VStack(alignment: .leading, spacing: 10) {
            Picker("Neighborhood", selection: $selectedNeighborhood) {
                Text(verbatim: "All Neighborhoods (\(neighborhoodPool.count))").tag("")
                ForEach(neighborhoods) { option in
                    Text(verbatim: "\(option.label) (\(option.count))").tag(option.id)
                }
            }

            Picker("Bike Brand", selection: $selectedBikeBrand) {
                Text(verbatim: "All Brands (\(brandPool.count))").tag("")
                Text(verbatim: "Unassigned Brand (\(unassignedBrandCount))").tag(Self.unassignedToken)
                Divider()
                ForEach(brands) { option in
                    Text(verbatim: "\(option.label) (\(option.count))").tag(option.id)
                }
            }

            Picker("Time of Day", selection: $selectedTimeOfDay) {
                Text(verbatim: "All Times (\(timePool.count))").tag(Optional<TimeOfDayBucket>.none)
                ForEach(TimeOfDayBucket.allCases, id: \.self) { bucket in
                    let count = timePool.filter { $0.timeOfDayBucket == bucket }.count
                    Text(verbatim: "\(bucket.displayLabel) (\(count))").tag(Optional(bucket))
                }
            }

            Picker("Bike State", selection: $selectedBikeState) {
                Text(verbatim: "All States (\(statePool.count))").tag(Optional<BikeState>.none)
                ForEach(BikeState.allCases, id: \.self) { state in
                    let count = statePool.filter { $0.bikeState == state }.count
                    Text(verbatim: "\(state.displayLabel) (\(count))").tag(Optional(state))
                }
            }

            Picker("Facing (Book)", selection: $selectedSaddleFacing) {
                Text(verbatim: "All Facing (\(facingPool.count))").tag(Optional<SaddleFacing>.none)
                ForEach(SaddleFacing.allCases, id: \.self) { facing in
                    let count = facingPool.filter { $0.saddleFacing == facing }.count
                    Text(verbatim: "\(facing.displayLabel) (\(count))").tag(Optional(facing))
                }
            }

            Picker("Integrity", selection: $selectedIntegrity) {
                Text(verbatim: "All Integrity (\(integrityPool.count))").tag(Optional<BagIntegrity>.none)
                ForEach(BagIntegrity.allCases, id: \.self) { item in
                    let count = integrityPool.filter { $0.integrity == item }.count
                    Text(verbatim: "\(item.displayLabel) (\(count))").tag(Optional(item))
                }
            }

            Picker("Camera", selection: $selectedCameraProfile) {
                Text(verbatim: "All Cameras (\(cameraPool.count))").tag(Optional<CameraProfile>.none)
                ForEach(CameraProfile.allCases, id: \.self) { profile in
                    let count = cameraPool.filter { $0.heroCapture?.cameraProfile == profile }.count
                    Text(verbatim: "\(profile.displayLabel) (\(count))").tag(Optional(profile))
                }
            }

            Divider()

            Toggle("Low Resolution", isOn: $onlyLowResolution)
            Toggle("Missing from Photos", isOn: $onlyMissingFromPhotos)
            Toggle("Has OCR Text", isOn: $onlyHasOCR)
        }
        .padding(14)
        .frame(width: 280)
    }

    private func gridView(
        filtered: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 190, maximum: 230), spacing: 14)],
                spacing: 16
            ) {
                ForEach(filtered) { specimen in
                    let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
                    let menuTargets = contextTargets(for: specimen, in: filtered)
                    CatalogTileView(
                        specimen: specimen,
                        isSelected: selectedIDs.contains(specimen.id),
                        effectiveTags: tags,
                        service: service,
                        onInspect: {
                            selectedIDs = [specimen.id]
                            anchorSelectionID = specimen.id
                            inspectedSpecimenID = specimen.id
                        }
                    )
                    .background(
                        RightClickObserver {
                            handleTileRightClick(specimen)
                        }
                    )
                    .onTapGesture(count: 2) {
                        selectedIDs = [specimen.id]
                        anchorSelectionID = specimen.id
                        inspectedSpecimenID = specimen.id
                    }
                    .onTapGesture {
                        handleTileTap(specimen, in: filtered)
                    }
                    .contextMenu {
                        tileContextMenu(
                            for: specimen,
                            targets: menuTargets,
                            tagsByID: tagsByID
                        )
                    }
                }
            }
            .padding(16)
        }
        .focusable()
        .focused($isGridFocused)
        .focusEffectDisabled()
        .onKeyPress { press in
            handleGridKeyPress(press, filtered: filtered)
        }
    }

    @ViewBuilder
    private func tileContextMenu(
        for specimen: Specimen,
        targets: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> some View {
        let confirmable = countConfirmable(in: targets, tagsByID: tagsByID, fields: .all)
        if confirmable > 0 {
            Button(targets.count > 1 ? "Confirm Model Tags (\(confirmable))" : "Confirm Model Tags") {
                service.confirmModelTags(for: targets, fields: .all)
            }
            Divider()
        }

        Menu(targets.count > 1 ? "Set Bag Origin (\(targets.count))" : "Set Bag Origin") {
            CentaurTaxonomyMenus.originMenuItems(options: originOptions) { selected in
                service.setBagOrigin(selected, for: targets)
            }
        }

        Menu(targets.count > 1 ? "Set Bag Color (\(targets.count))" : "Set Bag Color") {
            CentaurTaxonomyMenus.taxonomyMenuItems(options: colorOptions, clearTitle: "Clear Bag Color") { selected in
                service.setBagColor(selected, for: targets)
            }
        }

        Menu(targets.count > 1 ? "Set Bike Brand (\(targets.count))" : "Set Bike Brand") {
            CentaurTaxonomyMenus.taxonomyMenuItems(options: bikeBrandOptions, clearTitle: "Clear Bike Brand") { selected in
                service.setBikeBrand(selected, for: targets)
            }
        }

        bikeStateAndFacingMenus(for: targets)

        Menu("Status") {
            Button("Mark Refined") {
                service.setStatus(.curated, for: targets)
            }
            Button("Set Auto") {
                service.setStatus(.inbox, for: targets)
            }
            Button("Exclude") {
                service.setStatus(.archived, for: targets)
                selectedIDs.subtract(targets.map(\.id))
            }
        }

        Divider()

        Button("Inspect & Crop (Space)") {
            inspectedSpecimenID = specimen.id
        }
    }

    private func correctionBar(
        selected: [Specimen],
        filtered: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> some View {
        let confirmableSelected = countConfirmable(in: selected, tagsByID: tagsByID, fields: .all)
        let first = selected[0]

        return HStack(spacing: 10) {
            if selected.count == 1 {
                Text(verbatim: "1 selected · \(first.displayNeighborhood)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            } else {
                Text(verbatim: "\(selected.count) selected")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .fixedSize()
            }

            Button("All") {
                selectedIDs = Set(filtered.map(\.id))
                anchorSelectionID = filtered.first?.id
            }
            .controlSize(.small)
            .fixedSize()

            Button("Clear") {
                selectedIDs.removeAll()
                anchorSelectionID = nil
            }
            .controlSize(.small)
            .fixedSize()

            Divider()
                .frame(height: 16)

            Menu("Origin") {
                CentaurTaxonomyMenus.originMenuItems(options: originOptions) { choice in
                    service.setBagOrigin(choice, for: selected)
                }
            }
            .controlSize(.small)
            .fixedSize()

            Menu("Brand") {
                CentaurTaxonomyMenus.taxonomyMenuItems(options: bikeBrandOptions, clearTitle: "Clear Bike Brand") { choice in
                    service.setBikeBrand(choice, for: selected)
                }
            }
            .controlSize(.small)
            .fixedSize()

            Menu("More") {
                Menu("Set Bag Color") {
                    CentaurTaxonomyMenus.taxonomyMenuItems(options: colorOptions, clearTitle: "Clear Bag Color") { choice in
                        service.setBagColor(choice, for: selected)
                    }
                }
                bikeStateAndFacingMenus(for: selected)
                Divider()
                Button("Mark Refined") {
                    service.setStatus(.curated, for: selected)
                }
                Button("Set Auto") {
                    service.setStatus(.inbox, for: selected)
                }
            }
            .controlSize(.small)
            .fixedSize()

            if confirmableSelected > 0 {
                Button(selected.count > 1 ? "Confirm ML (\(confirmableSelected))" : "Confirm ML") {
                    service.confirmModelTags(for: selected, fields: .all)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
            }

            Spacer()

            Button("Exclude") {
                service.setStatus(.archived, for: selected)
                selectedIDs.subtract(selected.map(\.id))
            }
            .controlSize(.small)
            .fixedSize()

            Button("Inspect") {
                inspectedSpecimenID = first.id
            }
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func mapView(
        filtered: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> some View {
        let mapped = filtered.filter {
            $0.anchorLatitude != nil && $0.anchorLongitude != nil
        }

        return ZStack(alignment: .bottomLeading) {
            Map(position: $mapPosition, selection: $mapSelectedSpecimenID) {
                ForEach(mapped) { specimen in
                    if let lat = specimen.anchorLatitude, let lon = specimen.anchorLongitude {
                        Annotation(
                            specimen.slug ?? specimen.displayNeighborhood,
                            coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)
                        ) {
                            Circle()
                                .fill(pinColor(for: specimen))
                                .frame(width: mapSelectedSpecimenID == specimen.id ? 14 : 10, height: mapSelectedSpecimenID == specimen.id ? 14 : 10)
                                .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                                .shadow(radius: 2)
                        }
                        .tag(specimen.id)
                    }
                }
            }
            .mapControls {
                MapCompass()
                MapZoomStepper()
            }

            if let selectedID = mapSelectedSpecimenID,
               let specimen = mapped.first(where: { $0.id == selectedID }) {
                let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: specimen.displayNeighborhood)
                            .font(.headline)
                        Text(specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            if let origin = service.taxonomy.label(for: tags.bagOrigin, in: service.taxonomy.bagOrigin) {
                                Text(verbatim: tags.bagOriginSource == .model ? "\(origin) (ML)" : origin)
                                    .font(.caption)
                            }
                            if let color = service.taxonomy.label(for: tags.bagColor, in: service.taxonomy.bagColor) {
                                Text(verbatim: tags.bagColorSource == .model ? "\(color) (ML)" : color)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let brand = service.taxonomy.label(for: tags.bikeBrand, in: service.taxonomy.bikeBrand) {
                                Text(verbatim: tags.bikeBrandSource == .model ? "\(brand) (ML)" : brand)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button("Inspect") {
                        inspectedSpecimenID = specimen.id
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(16)
            }
        }
    }

    private func handleTileTap(_ specimen: Specimen, in filtered: [Specimen]) {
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

    private func handleTileRightClick(_ specimen: Specimen) {
        isGridFocused = true
        let updated = CatalogSelectionBehavior.selectionAfterRightClick(
            on: specimen.id,
            currentSelection: selectedIDs,
            currentAnchor: anchorSelectionID
        )
        selectedIDs = updated.selectedIDs
        anchorSelectionID = updated.anchorID
    }

    private func handleGridKeyPress(_ press: KeyPress, filtered: [Specimen]) -> KeyPress.Result {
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

    private func selectedSpecimens(in filtered: [Specimen]) -> [Specimen] {
        filtered.filter { selectedIDs.contains($0.id) }
    }

    private func activeSelection(in filtered: [Specimen]) -> Specimen? {
        if let anchor = anchorSelectionID,
           selectedIDs.contains(anchor),
           let match = filtered.first(where: { $0.id == anchor }) {
            return match
        }
        return filtered.first(where: { selectedIDs.contains($0.id) })
    }

    private func contextTargets(for specimen: Specimen, in filtered: [Specimen]) -> [Specimen] {
        if selectedIDs.contains(specimen.id) {
            let selected = selectedSpecimens(in: filtered)
            if !selected.isEmpty {
                return selected
            }
        }
        return [specimen]
    }

    private func countConfirmable(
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

    private func confirmScopeSummary(for fields: ConfirmMLFields) -> String {
        var names: [String] = []
        if fields.contains(.bagOrigin) { names.append("bag origin") }
        if fields.contains(.bagColor) { names.append("bag color") }
        if fields.contains(.bikeBrand) { names.append("bike brand") }
        return names.isEmpty ? "all" : names.joined(separator: ", ")
    }

    private func pinColor(for specimen: Specimen) -> Color {
        switch specimen.status {
        case .curated: return .green
        case .inbox: return .blue
        case .archived: return .gray
        }
    }

    @ViewBuilder
    private func bikeStateAndFacingMenus(for targets: [Specimen]) -> some View {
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

    private func resetFilters() {
        focusFilter = .live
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

private struct CatalogTileView: View {
    let specimen: Specimen
    let isSelected: Bool
    let effectiveTags: EffectiveSpecimenTags
    let service: PhotoIngestionService
    let onInspect: () -> Void

    @State private var croppedPreview: CGImage?

    var body: some View {
        let lowRes = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx)?.belowResolutionFloor ?? false
        let prediction = service.bagMLPredictions[specimen.id]
        let topCandidate = prediction?.topCandidates.first
        let brandDetail = service.bagMLBikeBrandDetails[specimen.id]

        let bagHuman = effectiveTags.bagOriginSource == .human
        let bagValueID = effectiveTags.bagOrigin ?? topCandidate?.label
        let bagLabel = bagValueID.map { service.taxonomy.label(for: $0, in: service.taxonomy.bagOrigin) ?? $0 }
        let bagConfidence: Double? = bagHuman ? nil : (effectiveTags.bagOriginConfidence ?? topCandidate?.confidence)
        let bagBelowThreshold = !bagHuman && effectiveTags.bagOrigin == nil && topCandidate != nil

        let colorHuman = effectiveTags.bagColorSource == .human
        let colorLabel = effectiveTags.bagColor.map { service.taxonomy.label(for: $0, in: service.taxonomy.bagColor) ?? $0 }

        let bikeHuman = effectiveTags.bikeBrandSource == .human
        let bikeValueID = effectiveTags.bikeBrand ?? brandDetail?.brandID
        let bikeLabel = bikeValueID.map { service.taxonomy.label(for: $0, in: service.taxonomy.bikeBrand) ?? $0 }
        let bikeConfidence: Double? = bikeHuman ? nil : (effectiveTags.bikeBrandConfidence ?? brandDetail?.confidence)
        let bikeBelowThreshold = !bikeHuman && effectiveTags.bikeBrand == nil && brandDetail != nil

        let isUnscanned = prediction == nil
            && effectiveTags.bagColor == nil
            && brandDetail == nil
            && !specimen.hasMissingHero
        let emptyPlaceholder = isUnscanned ? (service.isScanningBagML ? "Scanning..." : "Not scanned") : "Unset"

        VStack(alignment: .leading, spacing: 6) {
            Color.black.opacity(0.08)
                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                .overlay {
                    if let croppedPreview {
                        Image(decorative: croppedPreview, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .rotationEffect(.degrees(specimen.rotationDegrees))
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
                    if lowRes || specimen.hasMissingHero {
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
                Text(verbatim: specimen.displayNeighborhood)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if specimen.status == .archived {
                    Text("Excluded")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .fixedSize()
                }
            }

            Text(specimen.capturedAt.formatted(date: .abbreviated, time: .omitted))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 3) {
                tileVariableRow(
                    name: "Bag",
                    value: bagLabel,
                    isHuman: bagHuman,
                    confidence: bagConfidence,
                    isBelowThreshold: bagBelowThreshold,
                    emptyPlaceholder: emptyPlaceholder
                )
                tileVariableRow(
                    name: "Color",
                    value: colorLabel,
                    isHuman: colorHuman,
                    confidence: effectiveTags.bagColorConfidence,
                    swatchHex: effectiveTags.dominantColorHex
                )
                tileVariableRow(
                    name: "Bike",
                    value: bikeLabel,
                    isHuman: bikeHuman,
                    confidence: bikeConfidence,
                    isBelowThreshold: bikeBelowThreshold
                )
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
        .task(id: "\(specimen.id)#\(specimen.heroCapture?.localIdentifier ?? "")#\(specimen.cropX)#\(specimen.cropY)#\(specimen.cropWidth)#\(specimen.cropHeight)#\(specimen.rotationDegrees)") {
            guard let heroID = specimen.heroCapture?.localIdentifier else {
                croppedPreview = nil
                return
            }
            let thumbEdge = PhotoImageLoader.appThumbnailLongEdge
            if let cached = service.imageLoader.cachedImage(localIdentifier: heroID, targetLongEdge: thumbEdge) {
                croppedPreview = cached.dryCropping(normalizedCrop: specimen.framing.crop)
                return
            }
            guard let full = await service.imageLoader.loadImage(
                localIdentifier: heroID,
                targetLongEdge: thumbEdge,
                allowNetworkAccess: service.allowNetworkDownload
            ) else {
                croppedPreview = nil
                return
            }
            croppedPreview = full.dryCropping(normalizedCrop: specimen.framing.crop)
        }
    }

    private func tileVariableRow(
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

@MainActor
private final class RightClickHitDispatcher {
    static let shared = RightClickHitDispatcher()

    private let anchors = NSHashTable<RightClickAnchorView>.weakObjects()
    private var monitor: Any?

    private init() {}

    func register(_ view: RightClickAnchorView) {
        if !anchors.contains(view) {
            anchors.add(view)
        }
        installMonitorIfNeeded()
    }

    func unregister(_ view: RightClickAnchorView) {
        anchors.remove(view)
        if anchors.allObjects.isEmpty, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            MainActor.assumeIsolated {
                Self.shared.handle(event: event)
            }
            return event
        }
    }

    private func handle(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isRightClick = event.type == .rightMouseDown
        let isCtrlClick = event.type == .leftMouseDown
            && flags.contains(.control)
            && !flags.contains(.command)
        guard isRightClick || isCtrlClick else { return }
        guard let eventWindow = event.window, eventWindow.attachedSheet == nil else { return }

        for anchor in anchors.allObjects {
            guard anchor.window === eventWindow, !anchor.isHiddenOrHasHiddenAncestor else {
                continue
            }
            let localPoint = anchor.convert(event.locationInWindow, from: nil)
            if anchor.visibleRect.contains(localPoint) {
                anchor.onRightClick?()
                break
            }
        }
    }
}

@MainActor
private final class RightClickAnchorView: NSView {
    var onRightClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            RightClickHitDispatcher.shared.register(self)
        } else {
            RightClickHitDispatcher.shared.unregister(self)
        }
    }
}

private struct RightClickObserver: NSViewRepresentable {
    let onRightClick: () -> Void

    func makeNSView(context: Context) -> RightClickAnchorView {
        let view = RightClickAnchorView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: RightClickAnchorView, context: Context) {
        nsView.onRightClick = onRightClick
    }

    static func dismantleNSView(_ nsView: RightClickAnchorView, coordinator: ()) {
        nsView.onRightClick = nil
        RightClickHitDispatcher.shared.unregister(nsView)
    }
}
