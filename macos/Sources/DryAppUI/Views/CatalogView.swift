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

struct CatalogDetailSelection: Identifiable, Equatable {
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

struct CountedFilterOption: Identifiable, Hashable {
    let id: String
    let label: String
    let count: Int
}

struct CatalogTileMeta: Equatable, Sendable {
    let heroLocalID: String
    let crop: NormalizedRect
    let rotationDegrees: Double
    let lowRes: Bool
    let hasMissingHero: Bool
    let displayNeighborhood: String
    let isArchived: Bool
    let capturedDateText: String
    let bagLabel: String?
    let bagIsHuman: Bool
    let bagConfidence: Double?
    let bagBelowThreshold: Bool
    let colorLabel: String?
    let colorIsHuman: Bool
    let colorConfidence: Double?
    let dominantColorHex: String?
    let bikeLabel: String?
    let bikeIsHuman: Bool
    let bikeConfidence: Double?
    let bikeBelowThreshold: Bool
    let facingLabel: String?
    let facingIsHuman: Bool
    let facingConfidence: Double?
    let facingBelowThreshold: Bool
    let bikeStateLabel: String?
    let integrityLabel: String?
    let scaleText: String?
    let emptyPlaceholder: String
}

struct CatalogSnapshotKey: Equatable {
    let specimenCount: Int
    let syncGeneration: Int
    let bagMLVersion: Int
    let autoAcceptedCount: Int
    let isScanningBagML: Bool
    let resolutionFloorPx: Int
    let focusFilter: CatalogFocusFilter
    let sortOrder: CatalogSortOrder
    let selectedNeighborhood: String
    let selectedBikeBrand: String
    let selectedBagOrigin: String
    let selectedBagColor: String
    let selectedIntegrity: BagIntegrity?
    let selectedBikeState: BikeState?
    let selectedSaddleFacing: SaddleFacing?
    let selectedTimeOfDay: TimeOfDayBucket?
    let selectedCameraProfile: CameraProfile?
    let onlyLowResolution: Bool
    let onlyMissingFromPhotos: Bool
    let onlyHasOCR: Bool
    let searchText: String
}

@MainActor
final class CatalogSnapshotCache {
    var key: CatalogSnapshotKey?
    var snapshot: CatalogSnapshot?
}

struct CatalogSnapshot {
    let tagsByID: [UUID: EffectiveSpecimenTags]
    let tileMetaByID: [UUID: CatalogTileMeta]
    let filtered: [Specimen]
    let byID: [UUID: Specimen]
    let originOptions: [TaxonomyOption]
    let colorOptions: [TaxonomyOption]
    let bikeBrandOptions: [TaxonomyOption]
    let focusCounts: [CatalogFocusFilter: Int]
    let originPoolCount: Int
    let unassignedOriginCount: Int
    let availableOrigins: [CountedFilterOption]
    let colorPoolCount: Int
    let unassignedColorCount: Int
    let availableColors: [CountedFilterOption]
    let confirmableVisibleCount: Int
    let explicitSubsetActive: Bool
    let warmIDs: [String]
}

/// Single-screen Centaur workspace for scanning, filtering, batch correcting, and inspecting specimens.
public struct CatalogView: View {
    static let unassignedToken = "__unassigned__"
    static let tileDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    @Binding public var requestedOriginFilter: String?

    @State var displayMode: CatalogDisplayMode = .grid
    @State var sortOrder: CatalogSortOrder = .newest
    @State var focusFilter: CatalogFocusFilter = .live
    @State var showDuplicatesOnly: Bool = false
    @State var selectedNeighborhood: String = ""
    @State var selectedBikeBrand: String = ""
    @State var selectedBagOrigin: String = ""
    @State var selectedBagColor: String = ""
    @State var selectedIntegrity: BagIntegrity?
    @State var selectedBikeState: BikeState?
    @State var selectedSaddleFacing: SaddleFacing?
    @State var selectedTimeOfDay: TimeOfDayBucket?
    @State var selectedCameraProfile: CameraProfile?
    @State var onlyLowResolution: Bool = false
    @State var onlyMissingFromPhotos: Bool = false
    @State var onlyHasOCR: Bool = false
    @State var searchText: String = ""

    @State var selectedIDs: Set<UUID> = []
    @State var anchorSelectionID: UUID?
    @State var mapSelectedSpecimenID: UUID?
    @State var inspectedSpecimenID: UUID?
    @State var showFiltersPopover: Bool = false
    @State var isConfirmingVisibleML: Bool = false
    @State var snapshotCache = CatalogSnapshotCache()
    @State var hoveredTile = HoveredTileTracker()

    @FocusState var isSearchFocused: Bool
    @FocusState var isGridFocused: Bool

    @State var mapPosition: MapCameraPosition = .region(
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

    var activeConfirmFields: ConfirmMLFields {
        let originActive = !selectedBagOrigin.isEmpty && selectedBagOrigin != Self.unassignedToken
        let colorActive = !selectedBagColor.isEmpty && selectedBagColor != Self.unassignedToken
        let brandActive = !selectedBikeBrand.isEmpty && selectedBikeBrand != Self.unassignedToken
        var fields: ConfirmMLFields = []
        if originActive { fields.insert(.bagOrigin) }
        if colorActive { fields.insert(.bagColor) }
        if brandActive { fields.insert(.bikeBrand) }
        return fields.isEmpty ? .all : fields
    }

    var secondaryFilterCount: Int {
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

    var hasNonDefaultFilter: Bool {
        focusFilter != .live
            || showDuplicatesOnly
            || !selectedBagOrigin.isEmpty
            || !selectedBagColor.isEmpty
            || secondaryFilterCount > 0
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func currentSnapshotKey() -> CatalogSnapshotKey {
        CatalogSnapshotKey(
            specimenCount: specimens.count,
            syncGeneration: service.syncGeneration,
            bagMLVersion: service.bagMLVersion,
            autoAcceptedCount: service.autoAcceptedBagOriginIDs.count,
            isScanningBagML: service.isScanningBagML,
            resolutionFloorPx: service.resolutionFloorPx,
            focusFilter: focusFilter,
            sortOrder: sortOrder,
            selectedNeighborhood: selectedNeighborhood,
            selectedBikeBrand: selectedBikeBrand,
            selectedBagOrigin: selectedBagOrigin,
            selectedBagColor: selectedBagColor,
            selectedIntegrity: selectedIntegrity,
            selectedBikeState: selectedBikeState,
            selectedSaddleFacing: selectedSaddleFacing,
            selectedTimeOfDay: selectedTimeOfDay,
            selectedCameraProfile: selectedCameraProfile,
            onlyLowResolution: onlyLowResolution,
            onlyMissingFromPhotos: onlyMissingFromPhotos,
            onlyHasOCR: onlyHasOCR,
            searchText: searchText
        )
    }

    func getOrBuildSnapshot(for key: CatalogSnapshotKey) -> CatalogSnapshot {
        if snapshotCache.key == key, let existing = snapshotCache.snapshot {
            return existing
        }

        let tagsByID = buildEffectiveTagsByID()
        let filtered = filterAndSortSpecimens(tagsByID: tagsByID)
        let byID = Dictionary(specimens.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let originOptions = service.taxonomy.mergedOptions(
            base: service.taxonomy.bagOrigin,
            customValues: specimens.compactMap(\.bagOrigin)
        )
        let colorOptions = service.taxonomy.mergedOptions(
            base: service.taxonomy.bagColor,
            customValues: specimens.compactMap(\.bagColor)
        )
        let bikeBrandOptions = service.taxonomy.mergedOptions(
            base: service.taxonomy.bikeBrand,
            customValues: specimens.compactMap(\.bikeBrand)
        )

        var tileMetaByID: [UUID: CatalogTileMeta] = [:]
        tileMetaByID.reserveCapacity(specimens.count)
        let taxonomy = service.taxonomy
        let floorPx = service.resolutionFloorPx
        let scanning = service.isScanningBagML

        for specimen in specimens {
            let tags = tagsByID[specimen.id] ?? service.effectiveTags(for: specimen)
            let lowRes = specimen.resolutionAssessment(floorPx: floorPx)?.belowResolutionFloor ?? false
            let prediction = service.bagMLPredictions[specimen.id]
            let topCandidate = prediction?.topCandidates.first
            let brandDetail = service.bagMLBikeBrandDetails[specimen.id]

            let bagHuman = tags.bagOriginSource == .human
            let bagValueID = tags.bagOrigin ?? topCandidate?.label
            let bagLabel = bagValueID.map { taxonomy.label(for: $0, in: taxonomy.bagOrigin) ?? $0 }
            let bagConfidence: Double? = bagHuman ? nil : (tags.bagOriginConfidence ?? topCandidate?.confidence)
            let bagBelowThreshold = !bagHuman && tags.bagOrigin == nil && topCandidate != nil

            let colorHuman = tags.bagColorSource == .human
            let colorLabel = tags.bagColor.map { taxonomy.label(for: $0, in: taxonomy.bagColor) ?? $0 }

            let bikeHuman = tags.bikeBrandSource == .human
            let bikeValueID = tags.bikeBrand ?? brandDetail?.brandID
            let bikeLabel = bikeValueID.map { taxonomy.label(for: $0, in: taxonomy.bikeBrand) ?? $0 }
            let bikeConfidence: Double? = bikeHuman ? nil : (tags.bikeBrandConfidence ?? brandDetail?.confidence)
            let bikeBelowThreshold = !bikeHuman && tags.bikeBrand == nil && brandDetail != nil

            let facingDetail = service.bagMLSaddleFacingDetails[specimen.id]
            let facingHuman = tags.saddleFacingSource == .human
            let facingValueID = tags.saddleFacing ?? facingDetail?.facingID
            let facingLabel: String? = facingValueID.map { raw in
                switch raw {
                case "left": return "← Left"
                case "right": return "Right →"
                default: return raw.capitalized
                }
            }
            let facingConfidence: Double? = facingHuman ? nil : (tags.saddleFacingConfidence ?? facingDetail?.confidence)
            let facingBelowThreshold = !facingHuman && tags.saddleFacing == nil && facingDetail != nil

            let bikeStateLabel: String? = specimen.bikeState?.displayLabel
            let integrityLabel: String? = specimen.integrity?.displayLabel
            let coverage = service.bagMLService.cachedRecord(for: specimen.id)?.subjectFrameCoverage
            let scaleText: String? = coverage.map { "\(Int((min(max($0, 0), 1) * 100).rounded()))%" }

            let isUnscanned = prediction == nil
                && tags.bagColor == nil
                && brandDetail == nil
                && !specimen.hasMissingHero
            let emptyPlaceholder = isUnscanned ? (scanning ? "Scanning..." : "Not scanned") : "Unset"

            tileMetaByID[specimen.id] = CatalogTileMeta(
                heroLocalID: specimen.heroCapture?.localIdentifier ?? "",
                crop: specimen.framing.crop,
                rotationDegrees: specimen.rotationDegrees,
                lowRes: lowRes,
                hasMissingHero: specimen.hasMissingHero,
                displayNeighborhood: specimen.displayNeighborhood,
                isArchived: specimen.status == .archived,
                capturedDateText: Self.tileDateFormatter.string(from: specimen.capturedAt),
                bagLabel: bagLabel,
                bagIsHuman: bagHuman,
                bagConfidence: bagConfidence,
                bagBelowThreshold: bagBelowThreshold,
                colorLabel: colorLabel,
                colorIsHuman: colorHuman,
                colorConfidence: tags.bagColorConfidence,
                dominantColorHex: tags.dominantColorHex,
                bikeLabel: bikeLabel,
                bikeIsHuman: bikeHuman,
                bikeConfidence: bikeConfidence,
                bikeBelowThreshold: bikeBelowThreshold,
                facingLabel: facingLabel,
                facingIsHuman: facingHuman,
                facingConfidence: facingConfidence,
                facingBelowThreshold: facingBelowThreshold,
                bikeStateLabel: bikeStateLabel,
                integrityLabel: integrityLabel,
                scaleText: scaleText,
                emptyPlaceholder: emptyPlaceholder
            )
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let focusPool = facetPool(excluding: .focus, tagsByID: tagsByID, query: query)
        let originPool = facetPool(excluding: .bagOrigin, tagsByID: tagsByID, query: query)
        let colorPool = facetPool(excluding: .bagColor, tagsByID: tagsByID, query: query)

        var focusCounts: [CatalogFocusFilter: Int] = [:]
        for focus in CatalogFocusFilter.allCases {
            focusCounts[focus] = focusCount(for: focus, in: focusPool, tagsByID: tagsByID)
        }

        let origins = availableOrigins(in: originPool, tagsByID: tagsByID)
        let colors = availableColors(in: colorPool, tagsByID: tagsByID)
        let unassignedOriginCount = originPool.filter { tagsByID[$0.id]?.bagOrigin == nil }.count
        let unassignedColorCount = colorPool.filter { tagsByID[$0.id]?.bagColor == nil }.count
        let explicitSubsetActive = focusFilter == .modelGuesses
            || !selectedBagOrigin.isEmpty
            || !selectedBagColor.isEmpty
            || !selectedBikeBrand.isEmpty
            || !query.isEmpty
        let confirmableVisibleCount = countConfirmable(
            in: filtered,
            tagsByID: tagsByID,
            fields: activeConfirmFields
        )

        var warmIDs: [String] = []
        warmIDs.reserveCapacity(filtered.count)
        for specimen in filtered {
            if let localID = specimen.heroCapture?.localIdentifier {
                warmIDs.append(localID)
            }
        }

        let built = CatalogSnapshot(
            tagsByID: tagsByID,
            tileMetaByID: tileMetaByID,
            filtered: filtered,
            byID: byID,
            originOptions: originOptions,
            colorOptions: colorOptions,
            bikeBrandOptions: bikeBrandOptions,
            focusCounts: focusCounts,
            originPoolCount: originPool.count,
            unassignedOriginCount: unassignedOriginCount,
            availableOrigins: origins,
            colorPoolCount: colorPool.count,
            unassignedColorCount: unassignedColorCount,
            availableColors: colors,
            confirmableVisibleCount: confirmableVisibleCount,
            explicitSubsetActive: explicitSubsetActive,
            warmIDs: warmIDs
        )
        snapshotCache.key = key
        snapshotCache.snapshot = built
        return built
    }

    public var body: some View {
        let key = currentSnapshotKey()
        let snapshot = getOrBuildSnapshot(for: key)
        let filtered = snapshot.filtered
        let tagsByID = snapshot.tagsByID
        let selected = selectedSpecimens(in: filtered)
        let confirmFields = activeConfirmFields
        let confirmableVisibleCount = snapshot.confirmableVisibleCount

        VStack(spacing: 0) {
            filterToolbar(snapshot: snapshot)
            Divider()

            if showDuplicatesOnly && displayMode == .grid {
                duplicateGroupsView(snapshot: snapshot)
            } else if filtered.isEmpty {
                ContentUnavailableView(
                    "No Matching Bikes",
                    systemImage: "photo.stack",
                    description: Text("Adjust filters or run Sync to import photos from \(service.albumTitle).")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch displayMode {
                case .grid:
                    gridView(snapshot: snapshot)
                case .map:
                    mapView(filtered: filtered, tagsByID: tagsByID)
                }

                if displayMode == .grid && !selected.isEmpty {
                    Divider()
                    correctionBar(selected: selected, snapshot: snapshot)
                }
            }
        }
        .onAppear {
            applyRequestedOriginFilter()
        }
        .onChange(of: requestedOriginFilter) { _, _ in
            applyRequestedOriginFilter()
        }
        .task(id: key) {
            service.imageLoader.warmAssets(for: snapshot.warmIDs)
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
                originOptions: snapshot.originOptions,
                colorOptions: snapshot.colorOptions,
                bikeBrandOptions: snapshot.bikeBrandOptions,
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
}
