import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

// Catalog filter bar and the secondary filters popover.
extension CatalogView {
    func filterToolbar(snapshot: CatalogSnapshot) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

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
                    Text(verbatim: "\(focus.displayLabel) (\(snapshot.focusCounts[focus] ?? 0))").tag(focus)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()

            Picker(selection: $selectedBagOrigin) {
                Text(verbatim: "All Origins (\(snapshot.originPoolCount))").tag("")
                Text(verbatim: "Unassigned Origin (\(snapshot.unassignedOriginCount))").tag(Self.unassignedToken)
                Divider()
                ForEach(snapshot.availableOrigins) { option in
                    Text(verbatim: "\(option.label) (\(option.count))").tag(option.id)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()

            Picker(selection: $selectedBagColor) {
                Text(verbatim: "All Colors (\(snapshot.colorPoolCount))").tag("")
                Text(verbatim: "Unassigned Color (\(snapshot.unassignedColorCount))").tag(Self.unassignedToken)
                Divider()
                ForEach(snapshot.availableColors) { option in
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
                secondaryFiltersPopover(tagsByID: snapshot.tagsByID, query: query)
            }

            if !service.duplicateGroups.isEmpty || showDuplicatesOnly {
                Toggle(isOn: $showDuplicatesOnly) {
                    Label(
                        "Duplicates (\(service.duplicateGroups.count))",
                        systemImage: "square.on.square"
                    )
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .fixedSize()
                .help("Show grouped duplicate sightings with quick Keep/Merge actions")
            }

            Button("Review 1-by-1") {
                if let target = activeSelection(in: snapshot.filtered) ?? snapshot.filtered.first {
                    inspectedSpecimenID = target.id
                }
            }
            .controlSize(.small)
            .disabled(snapshot.filtered.isEmpty)
            .fixedSize()
            .help("Review filtered bikes one by one with per-variable confidence scores")

            Spacer(minLength: 8)

            if snapshot.confirmableVisibleCount > 0 && snapshot.explicitSubsetActive {
                Button("Confirm \(snapshot.confirmableVisibleCount) ML") {
                    isConfirmingVisibleML = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()
                .help("Mark visible model tags as hand-verified so the model trains on them")
            }

            Text(verbatim: "\(snapshot.filtered.count) / \(specimens.count)")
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

    func secondaryFiltersPopover(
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
}
