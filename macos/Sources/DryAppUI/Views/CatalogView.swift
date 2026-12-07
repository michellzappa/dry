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

/// Sort order for Catalog browsing.
public enum CatalogSortOrder: String, CaseIterable, Sendable {
    case newest
    case oldest
    case slug
    case neighborhood

    public var displayLabel: String {
        switch self {
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .slug: return "Slug"
        case .neighborhood: return "Neighborhood"
        }
    }
}

/// Filter over whether displayed tags come from the on-device model or human confirmation.
public enum CatalogTagSourceFilter: String, CaseIterable, Sendable {
    case all
    case modelOnly
    case humanOnly

    public var displayLabel: String {
        switch self {
        case .all: return "All Sources"
        case .modelOnly: return "Model Guesses"
        case .humanOnly: return "Hand-Verified"
        }
    }
}

private struct CatalogZoomSelection: Identifiable, Equatable {
    let id: UUID
}

/// Grid and Amsterdam MapKit Centaur workspace for filtering effective tags and correcting exceptions in place.
public struct CatalogView: View {
    private static let unassignedToken = "__unassigned__"

    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    public let onOpenInTriage: (Specimen, [UUID]?, String?) -> Void

    @State private var displayMode: CatalogDisplayMode = .grid
    @State private var sortOrder: CatalogSortOrder = .newest
    @State private var statusFilter: TriageQueueFilter = .live
    @State private var tagSourceFilter: CatalogTagSourceFilter = .all
    @State private var selectedNeighborhood: String = ""
    @State private var selectedBikeBrand: String = ""
    @State private var selectedBagOrigin: String = ""
    @State private var selectedBagColor: String = ""
    @State private var selectedIntegrity: BagIntegrity?
    @State private var selectedCameraProfile: CameraProfile?
    @State private var onlyLowResolution: Bool = false
    @State private var onlyMissingFromPhotos: Bool = false
    @State private var onlyHasMLPrediction: Bool = false
    @State private var searchText: String = ""

    @State private var selectedIDs: Set<UUID> = []
    @State private var anchorSelectionID: UUID?
    @State private var mapSelectedSpecimenID: UUID?
    @State private var zoomedSpecimenID: UUID?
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
        onOpenInTriage: @escaping (Specimen, [UUID]?, String?) -> Void
    ) {
        self.service = service
        self.specimens = specimens
        self.onOpenInTriage = onOpenInTriage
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

    private var availableNeighborhoods: [String] {
        Array(Set(specimens.map(\.displayNeighborhood))).sorted()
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

    private var hasNonDefaultFilter: Bool {
        statusFilter != .live
            || tagSourceFilter != .all
            || !selectedNeighborhood.isEmpty
            || !selectedBikeBrand.isEmpty
            || !selectedBagOrigin.isEmpty
            || !selectedBagColor.isEmpty
            || selectedIntegrity != nil
            || selectedCameraProfile != nil
            || onlyLowResolution
            || onlyMissingFromPhotos
            || onlyHasMLPrediction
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
                confirmFields: confirmFields,
                confirmableVisibleCount: confirmableVisibleCount
            )
            Divider()

            if filtered.isEmpty {
                ContentUnavailableView(
                    "No Matching Specimens",
                    systemImage: "photo.stack",
                    description: Text("Adjust Catalog filters or sync new photos from BikeBags.")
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
        .sheet(
            item: Binding<CatalogZoomSelection?>(
                get: { zoomedSpecimenID.map(CatalogZoomSelection.init(id:)) },
                set: { zoomedSpecimenID = $0?.id }
            )
        ) { selection in
            BagMLZoomSheet(
                service: service,
                specimens: specimens,
                queue: filtered,
                brandOptions: originOptions,
                colorOptions: colorOptions,
                bikeBrandOptions: bikeBrandOptions,
                advanceOnOriginEdit: false,
                initialSpecimenID: selection.id,
                onClose: {
                    zoomedSpecimenID = nil
                },
                onOpenInTriage: { target in
                    zoomedSpecimenID = nil
                    openInScopedTriage(target, filtered: filtered)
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

    private func buildEffectiveTagsByID() -> [UUID: EffectiveSpecimenTags] {
        var map: [UUID: EffectiveSpecimenTags] = [:]
        map.reserveCapacity(specimens.count)
        for specimen in specimens {
            map[specimen.id] = service.effectiveTags(for: specimen)
        }
        return map
    }

    private func availableOrigins(tagsByID: [UUID: EffectiveSpecimenTags]) -> [String] {
        let values = Set(specimens.compactMap { tagsByID[$0.id]?.bagOrigin })
        return values.sorted { lhs, rhs in
            let lLabel = service.taxonomy.label(for: lhs, in: service.taxonomy.bagOrigin) ?? lhs
            let rLabel = service.taxonomy.label(for: rhs, in: service.taxonomy.bagOrigin) ?? rhs
            return lLabel.localizedCaseInsensitiveCompare(rLabel) == .orderedAscending
        }
    }

    private func availableColors(tagsByID: [UUID: EffectiveSpecimenTags]) -> [String] {
        let values = Set(specimens.compactMap { tagsByID[$0.id]?.bagColor })
        return values.sorted { lhs, rhs in
            let lLabel = service.taxonomy.label(for: lhs, in: service.taxonomy.bagColor) ?? lhs
            let rLabel = service.taxonomy.label(for: rhs, in: service.taxonomy.bagColor) ?? rhs
            return lLabel.localizedCaseInsensitiveCompare(rLabel) == .orderedAscending
        }
    }

    private func availableBrands(tagsByID: [UUID: EffectiveSpecimenTags]) -> [String] {
        let values = Set(specimens.compactMap { tagsByID[$0.id]?.bikeBrand })
        return values.sorted { lhs, rhs in
            let lLabel = service.taxonomy.label(for: lhs, in: service.taxonomy.bikeBrand) ?? lhs
            let rLabel = service.taxonomy.label(for: rhs, in: service.taxonomy.bikeBrand) ?? rhs
            return lLabel.localizedCaseInsensitiveCompare(rLabel) == .orderedAscending
        }
    }

    private func filterAndSortSpecimens(
        tagsByID: [UUID: EffectiveSpecimenTags]
    ) -> [Specimen] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasSpecificOrigin = !selectedBagOrigin.isEmpty && selectedBagOrigin != Self.unassignedToken
        let hasSpecificColor = !selectedBagColor.isEmpty && selectedBagColor != Self.unassignedToken
        let hasSpecificBrand = !selectedBikeBrand.isEmpty && selectedBikeBrand != Self.unassignedToken

        let filtered = specimens.filter { specimen in
            switch statusFilter {
            case .live:
                guard specimen.status != .archived else { return false }
            case .inbox:
                guard specimen.status == .inbox else { return false }
            case .curated:
                guard specimen.status == .curated else { return false }
            case .archived:
                guard specimen.status == .archived else { return false }
            case .all:
                break
            }

            if !selectedNeighborhood.isEmpty && specimen.displayNeighborhood != selectedNeighborhood {
                return false
            }

            let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)

            if selectedBikeBrand == Self.unassignedToken {
                if tags.bikeBrand != nil { return false }
            } else if !selectedBikeBrand.isEmpty && tags.bikeBrand != selectedBikeBrand {
                return false
            }

            if selectedBagOrigin == Self.unassignedToken {
                if tags.bagOrigin != nil { return false }
            } else if !selectedBagOrigin.isEmpty && tags.bagOrigin != selectedBagOrigin {
                return false
            }

            if selectedBagColor == Self.unassignedToken {
                if tags.bagColor != nil { return false }
            } else if !selectedBagColor.isEmpty && tags.bagColor != selectedBagColor {
                return false
            }

            switch tagSourceFilter {
            case .all:
                break
            case .modelOnly:
                if hasSpecificOrigin || hasSpecificColor || hasSpecificBrand {
                    let anyModel = (hasSpecificOrigin && tags.bagOriginSource == .model)
                        || (hasSpecificColor && tags.bagColorSource == .model)
                        || (hasSpecificBrand && tags.bikeBrandSource == .model)
                    if !anyModel { return false }
                } else if !tags.hasAnyModelTag {
                    return false
                }
            case .humanOnly:
                if hasSpecificOrigin || hasSpecificColor || hasSpecificBrand {
                    if hasSpecificOrigin && tags.bagOriginSource != .human { return false }
                    if hasSpecificColor && tags.bagColorSource != .human { return false }
                    if hasSpecificBrand && tags.bikeBrandSource != .human { return false }
                } else if !tags.hasAnyHumanTag {
                    return false
                }
            }

            if let selectedIntegrity, specimen.integrity != selectedIntegrity {
                return false
            }
            if let selectedCameraProfile, specimen.heroCapture?.cameraProfile != selectedCameraProfile {
                return false
            }
            if onlyLowResolution {
                let low = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx)?.belowResolutionFloor ?? false
                if !low { return false }
            }
            if onlyMissingFromPhotos && !specimen.hasMissingHero {
                return false
            }
            if onlyHasMLPrediction {
                let hasML = !(service.bagMLPredictions[specimen.id]?.topCandidates.isEmpty ?? true)
                if !hasML { return false }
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

        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .newest:
                return lhs.capturedAt > rhs.capturedAt
            case .oldest:
                return lhs.capturedAt < rhs.capturedAt
            case .slug:
                let ls = lhs.slug ?? "zzzz"
                let rs = rhs.slug ?? "zzzz"
                return ls == rs ? lhs.capturedAt < rhs.capturedAt : ls < rs
            case .neighborhood:
                let ln = lhs.displayNeighborhood
                let rn = rhs.displayNeighborhood
                return ln == rn ? lhs.capturedAt > rhs.capturedAt : ln < rn
            }
        }
    }

    private func filterToolbar(
        filtered: [Specimen],
        tagsByID: [UUID: EffectiveSpecimenTags],
        confirmFields: ConfirmMLFields,
        confirmableVisibleCount: Int
    ) -> some View {
        let origins = availableOrigins(tagsByID: tagsByID)
        let colors = availableColors(tagsByID: tagsByID)
        let brands = availableBrands(tagsByID: tagsByID)

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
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

                Picker(selection: $statusFilter) {
                    ForEach(TriageQueueFilter.allCases, id: \.self) { status in
                        Text(status.displayLabel).tag(status)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .fixedSize()

                Picker(selection: $tagSourceFilter) {
                    ForEach(CatalogTagSourceFilter.allCases, id: \.self) { source in
                        Text(source.displayLabel).tag(source)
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
                    .frame(minWidth: 150, maxWidth: 230)

                Spacer(minLength: 8)

                if confirmableVisibleCount > 0 {
                    Button("Confirm \(confirmableVisibleCount) ML") {
                        isConfirmingVisibleML = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .fixedSize()
                    .help("Mark visible model tags as hand-verified so the model trains on them")
                }

                if let target = activeSelection(in: filtered) ?? filtered.first {
                    Button(hasNonDefaultFilter ? "Edit Filtered (\(filtered.count))" : "Open Triage") {
                        openInScopedTriage(target, filtered: filtered)
                    }
                    .controlSize(.small)
                    .fixedSize()
                }

                Text(verbatim: "\(filtered.count) / \(specimens.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Button("Reset") {
                    resetFilters()
                }
                .controlSize(.small)
                .fixedSize()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Picker(selection: $selectedNeighborhood) {
                        Text("All Neighborhoods").tag("")
                        ForEach(availableNeighborhoods, id: \.self) { name in
                            Text(verbatim: name).tag(name)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedBagOrigin) {
                        Text("All Origins").tag("")
                        Text("Unassigned Origin").tag(Self.unassignedToken)
                        Divider()
                        ForEach(origins, id: \.self) { origin in
                            Text(verbatim: service.taxonomy.label(for: origin, in: service.taxonomy.bagOrigin) ?? origin).tag(origin)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedBagColor) {
                        Text("All Colors").tag("")
                        Text("Unassigned Color").tag(Self.unassignedToken)
                        Divider()
                        ForEach(colors, id: \.self) { color in
                            Text(verbatim: service.taxonomy.label(for: color, in: service.taxonomy.bagColor) ?? color).tag(color)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedBikeBrand) {
                        Text("All Brands").tag("")
                        Text("Unassigned Brand").tag(Self.unassignedToken)
                        Divider()
                        ForEach(brands, id: \.self) { brand in
                            Text(verbatim: service.taxonomy.label(for: brand, in: service.taxonomy.bikeBrand) ?? brand).tag(brand)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedIntegrity) {
                        Text("All Integrity").tag(Optional<BagIntegrity>.none)
                        ForEach(BagIntegrity.allCases, id: \.self) { item in
                            Text(item.displayLabel).tag(Optional(item))
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedCameraProfile) {
                        Text("All Cameras").tag(Optional<CameraProfile>.none)
                        ForEach(CameraProfile.allCases, id: \.self) { profile in
                            Text(verbatim: profile.displayLabel).tag(Optional(profile))
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Toggle("Low Res", isOn: $onlyLowResolution)
                        .fixedSize()
                    Toggle("Missing", isOn: $onlyMissingFromPhotos)
                        .fixedSize()
                    Toggle("Has ML", isOn: $onlyHasMLPrediction)
                        .fixedSize()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                        onZoom: {
                            selectedIDs = [specimen.id]
                            anchorSelectionID = specimen.id
                            zoomedSpecimenID = specimen.id
                        }
                    )
                    .onTapGesture(count: 2) {
                        openInScopedTriage(specimen, filtered: filtered)
                    }
                    .onTapGesture {
                        handleTileTap(specimen, in: filtered)
                    }
                    .contextMenu {
                        tileContextMenu(
                            for: specimen,
                            targets: menuTargets,
                            filtered: filtered,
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
        filtered: [Specimen],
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

        Button("Zoom & Quick Tag (Space)") {
            zoomedSpecimenID = specimen.id
        }

        Button("Open in Triage (↩)") {
            openInScopedTriage(specimen, filtered: filtered)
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

            Menu("Color") {
                CentaurTaxonomyMenus.taxonomyMenuItems(options: colorOptions, clearTitle: "Clear Bag Color") { choice in
                    service.setBagColor(choice, for: selected)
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

            Button("Zoom") {
                zoomedSpecimenID = first.id
            }
            .controlSize(.small)
            .fixedSize()

            Button("Triage") {
                openInScopedTriage(first, filtered: filtered)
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

                    Button("Zoom") {
                        zoomedSpecimenID = specimen.id
                    }

                    Button("Open in Triage") {
                        openInScopedTriage(specimen, filtered: filtered)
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

    private func handleGridKeyPress(_ press: KeyPress, filtered: [Specimen]) -> KeyPress.Result {
        guard !isSearchFocused else { return .ignored }

        if press.modifiers.contains(.command) && press.characters.lowercased() == "a" {
            selectedIDs = Set(filtered.map(\.id))
            anchorSelectionID = filtered.first?.id
            return .handled
        }

        guard press.modifiers.isEmpty else { return .ignored }

        switch press.key {
        case .space:
            if let target = activeSelection(in: filtered) ?? filtered.first {
                zoomedSpecimenID = target.id
                return .handled
            }
        case .return:
            if let target = activeSelection(in: filtered) {
                openInScopedTriage(target, filtered: filtered)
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

    private func openInScopedTriage(_ specimen: Specimen, filtered: [Specimen]) {
        guard hasNonDefaultFilter else {
            onOpenInTriage(specimen, nil, nil)
            return
        }
        let ids = filtered.map(\.id)
        let label = activeScopeDescription(count: ids.count) ?? "\(ids.count) bikes"
        onOpenInTriage(specimen, ids, label)
    }

    private func activeScopeDescription(count: Int) -> String? {
        var parts: [String] = []
        if statusFilter != .live {
            parts.append(statusFilter.displayLabel)
        }
        if tagSourceFilter != .all {
            parts.append(tagSourceFilter.displayLabel)
        }
        if !selectedNeighborhood.isEmpty {
            parts.append(selectedNeighborhood)
        }
        if selectedBagOrigin == Self.unassignedToken {
            parts.append("No Origin")
        } else if !selectedBagOrigin.isEmpty {
            parts.append(service.taxonomy.label(for: selectedBagOrigin, in: service.taxonomy.bagOrigin) ?? selectedBagOrigin)
        }
        if selectedBagColor == Self.unassignedToken {
            parts.append("No Color")
        } else if !selectedBagColor.isEmpty {
            parts.append(service.taxonomy.label(for: selectedBagColor, in: service.taxonomy.bagColor) ?? selectedBagColor)
        }
        if selectedBikeBrand == Self.unassignedToken {
            parts.append("No Brand")
        } else if !selectedBikeBrand.isEmpty {
            parts.append(service.taxonomy.label(for: selectedBikeBrand, in: service.taxonomy.bikeBrand) ?? selectedBikeBrand)
        }
        if let selectedIntegrity {
            parts.append(selectedIntegrity.displayLabel)
        }
        if let selectedCameraProfile {
            parts.append(selectedCameraProfile.displayLabel)
        }
        if onlyLowResolution { parts.append("Low Res") }
        if onlyMissingFromPhotos { parts.append("Missing") }
        if onlyHasMLPrediction { parts.append("Has ML") }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            parts.append("\"\(trimmed)\"")
        }
        guard !parts.isEmpty else { return nil }
        return "\(parts.joined(separator: ", ")) (\(count))"
    }

    private func pinColor(for specimen: Specimen) -> Color {
        switch specimen.status {
        case .curated: return .green
        case .inbox: return .blue
        case .archived: return .gray
        }
    }

    private func resetFilters() {
        statusFilter = .live
        tagSourceFilter = .all
        selectedNeighborhood = ""
        selectedBikeBrand = ""
        selectedBagOrigin = ""
        selectedBagColor = ""
        selectedIntegrity = nil
        selectedCameraProfile = nil
        onlyLowResolution = false
        onlyMissingFromPhotos = false
        onlyHasMLPrediction = false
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
    let onZoom: () -> Void

    @State private var croppedPreview: CGImage?

    var body: some View {
        let lowRes = specimen.resolutionAssessment(floorPx: service.resolutionFloorPx)?.belowResolutionFloor ?? false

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
                    Button(action: onZoom) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(.black.opacity(0.6), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help("Zoom & Quick Tag (Space)")
                }

            HStack {
                Text(verbatim: specimen.displayNeighborhood)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(specimen.status.displayLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            Text(specimen.capturedAt.formatted(date: .abbreviated, time: .omitted))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 4) {
                if let origin = service.taxonomy.label(for: effectiveTags.bagOrigin, in: service.taxonomy.bagOrigin) {
                    let isModel = effectiveTags.bagOriginSource == .model
                    let pctText = effectiveTags.bagOriginConfidence.map { " \(Int(($0 * 100.0).rounded()))%" } ?? " ML"
                    Text(verbatim: isModel ? "\(origin)\(pctText)" : origin)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(isModel ? .blue : .primary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            isModel ? Color.blue.opacity(0.13) : Color.secondary.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(isModel ? Color.blue.opacity(0.4) : Color.clear, lineWidth: 0.75)
                        )
                }

                if let brand = service.taxonomy.label(for: effectiveTags.bikeBrand, in: service.taxonomy.bikeBrand) {
                    let isModel = effectiveTags.bikeBrandSource == .model
                    Text(verbatim: isModel ? "\(brand) · ML" : brand)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(isModel ? .secondary : .primary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            isModel ? Color.secondary.opacity(0.11) : Color.secondary.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                }

                Spacer(minLength: 0)
            }
            .frame(height: 18)

            HStack(spacing: 4) {
                if let colorLabel = service.taxonomy.label(for: effectiveTags.bagColor, in: service.taxonomy.bagColor) {
                    let isModel = effectiveTags.bagColorSource == .model
                    HStack(spacing: 4) {
                        if let swatch = Color.fromHex(effectiveTags.dominantColorHex) {
                            Circle()
                                .fill(swatch)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                        }
                        Text(verbatim: isModel ? "\(colorLabel) · ML" : colorLabel)
                            .font(.caption2)
                            .lineLimit(1)
                            .foregroundStyle(isModel ? .secondary : .primary)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        isModel ? Color.secondary.opacity(0.10) : Color.secondary.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                }

                if !effectiveTags.ocrTokens.isEmpty {
                    Text("OCR")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                }

                Spacer(minLength: 0)
            }
            .frame(height: 18)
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
        .task(id: "\(specimen.id)#\(specimen.heroCapture?.localIdentifier ?? "")#\(specimen.cropX)#\(specimen.cropY)#\(specimen.cropWidth)#\(specimen.cropHeight)") {
            guard let heroID = specimen.heroCapture?.localIdentifier else {
                croppedPreview = nil
                return
            }
            guard let full = await service.imageLoader.loadImage(
                localIdentifier: heroID,
                targetLongEdge: 560,
                allowNetworkAccess: service.allowNetworkDownload
            ) else {
                croppedPreview = nil
                return
            }
            let crop = specimen.framing.crop
            let cropRect = CGRect(
                x: crop.x * Double(full.width),
                y: crop.y * Double(full.height),
                width: max(crop.width * Double(full.width), 1),
                height: max(crop.height * Double(full.height), 1)
            ).integral
            croppedPreview = full.cropping(to: cropRect) ?? full
        }
    }
}

private extension Color {
    static func fromHex(_ hex: String?) -> Color? {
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
