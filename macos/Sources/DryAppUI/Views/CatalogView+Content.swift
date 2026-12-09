import AppKit
import CoreGraphics
import DryCore
import MapKit
import SwiftUI

// Catalog content: duplicate groups, grid, tile context menu, correction bar, and map.
extension CatalogView {
    @ViewBuilder
    func duplicateGroupsView(snapshot: CatalogSnapshot) -> some View {
        if service.duplicateGroups.isEmpty {
            ContentUnavailableView(
                "No Suspected Duplicates",
                systemImage: "checkmark.circle",
                description: Text("All flagged duplicate clusters are resolved or dismissed.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(service.duplicateGroups) { group in
                        let members = group.memberIDs.compactMap { snapshot.byID[$0] }
                        if members.count >= 2 {
                            let simPct = Int((group.maxSimilarity * 100.0).rounded())
                            let distText = group.minDistanceMeters.map { "\(Int($0.rounded()))m apart" } ?? "no GPS"
                            let minutes = Int((group.maxTimeDeltaSeconds / 60.0).rounded())
                            let timeText = minutes < 60 ? "\(minutes)m span" : "\(minutes / 60)h span"

                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(verbatim: "\(members.count) photos · Similarity \(simPct)% · \(distText) · \(timeText)")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("Keep All") {
                                        service.dismissDuplicateGroup(group)
                                    }
                                    .controlSize(.small)
                                    .fixedSize()
                                }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 12) {
                                        ForEach(members) { member in
                                            if let meta = snapshot.tileMetaByID[member.id] {
                                                VStack(alignment: .leading, spacing: 6) {
                                                    CatalogTileView(
                                                        specimenID: member.id,
                                                        isSelected: false,
                                                        meta: meta,
                                                        imageLoader: service.imageLoader,
                                                        allowNetworkDownload: service.allowNetworkDownload,
                                                        onInspect: {
                                                            inspectedSpecimenID = member.id
                                                        }
                                                    )
                                                    .equatable()
                                                    .frame(width: 200)
                                                    .onTapGesture(count: 2) {
                                                        inspectedSpecimenID = member.id
                                                    }

                                                    Button("Keep This One") {
                                                        service.keepSpecimen(member.id, mergingGroup: group)
                                                    }
                                                    .buttonStyle(.borderedProminent)
                                                    .controlSize(.small)
                                                    .frame(maxWidth: .infinity)
                                                }
                                                .frame(width: 200)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1)
                            )
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    func gridView(snapshot: CatalogSnapshot) -> some View {
        let filtered = snapshot.filtered
        return ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 190, maximum: 230), spacing: 14)],
                spacing: 16
            ) {
                ForEach(filtered) { specimen in
                    if let meta = snapshot.tileMetaByID[specimen.id] {
                        CatalogTileView(
                            specimenID: specimen.id,
                            isSelected: selectedIDs.contains(specimen.id),
                            meta: meta,
                            imageLoader: service.imageLoader,
                            allowNetworkDownload: service.allowNetworkDownload,
                            onInspect: {
                                selectedIDs = [specimen.id]
                                anchorSelectionID = specimen.id
                                inspectedSpecimenID = specimen.id
                            }
                        )
                        .equatable()
                        .onHover { inside in
                            hoveredTile.update(specimen.id, inside: inside)
                        }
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
                                snapshot: snapshot
                            )
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(
            // One observer for the whole grid. It selects the tile under the pointer,
            // which SwiftUI hover tracks exactly; per-tile frame checks picked a neighbour.
            RightClickObserver {
                if let id = hoveredTile.id, let specimen = filtered.first(where: { $0.id == id }) {
                    handleTileRightClick(specimen)
                }
            }
        )
        .focusable()
        .focused($isGridFocused)
        .focusEffectDisabled()
        .onKeyPress { press in
            handleGridKeyPress(press, filtered: filtered)
        }
    }

    @ViewBuilder
    func tileContextMenu(
        for specimen: Specimen,
        snapshot: CatalogSnapshot
    ) -> some View {
        let targets = contextTargets(for: specimen, in: snapshot.filtered)
        let confirmable = countConfirmable(in: targets, tagsByID: snapshot.tagsByID, fields: .all)
        if confirmable > 0 {
            Button(targets.count > 1 ? "Confirm Model Tags (\(confirmable))" : "Confirm Model Tags") {
                service.confirmModelTags(for: targets, fields: .all)
            }
            Divider()
        }

        Menu(targets.count > 1 ? "Set Bag Origin (\(targets.count))" : "Set Bag Origin") {
            CentaurTaxonomyMenus.originMenuItems(options: snapshot.originOptions) { selected in
                service.setBagOrigin(selected, for: targets)
            }
        }

        Menu(targets.count > 1 ? "Set Bag Color (\(targets.count))" : "Set Bag Color") {
            CentaurTaxonomyMenus.taxonomyMenuItems(options: snapshot.colorOptions, clearTitle: "Clear Bag Color") { selected in
                service.setBagColor(selected, for: targets)
            }
        }

        Menu(targets.count > 1 ? "Set Bike Brand (\(targets.count))" : "Set Bike Brand") {
            CentaurTaxonomyMenus.taxonomyMenuItems(options: snapshot.bikeBrandOptions, clearTitle: "Clear Bike Brand") { selected in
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

    func correctionBar(
        selected: [Specimen],
        snapshot: CatalogSnapshot
    ) -> some View {
        let confirmableSelected = countConfirmable(in: selected, tagsByID: snapshot.tagsByID, fields: .all)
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
                selectedIDs = Set(snapshot.filtered.map(\.id))
                anchorSelectionID = snapshot.filtered.first?.id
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
                CentaurTaxonomyMenus.originMenuItems(options: snapshot.originOptions) { choice in
                    service.setBagOrigin(choice, for: selected)
                }
            }
            .controlSize(.small)
            .fixedSize()

            Menu("Brand") {
                CentaurTaxonomyMenus.taxonomyMenuItems(options: snapshot.bikeBrandOptions, clearTitle: "Clear Bike Brand") { choice in
                    service.setBikeBrand(choice, for: selected)
                }
            }
            .controlSize(.small)
            .fixedSize()

            Menu("More") {
                Menu("Set Bag Color") {
                    CentaurTaxonomyMenus.taxonomyMenuItems(options: snapshot.colorOptions, clearTitle: "Clear Bag Color") { choice in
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

    func mapView(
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
}
