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

/// Grid and Amsterdam MapKit browser for filtering curated and inbox Specimens.
public struct CatalogView: View {
    @Bindable public var service: PhotoIngestionService
    public let specimens: [Specimen]
    public let onOpenInTriage: (Specimen) -> Void

    @State private var displayMode: CatalogDisplayMode = .grid
    @State private var sortOrder: CatalogSortOrder = .newest
    @State private var statusFilter: TriageQueueFilter = .all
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
    @State private var selectedSpecimenID: UUID?

    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.3676, longitude: 4.9041),
            span: MKCoordinateSpan(latitudeDelta: 0.09, longitudeDelta: 0.12)
        )
    )

    public init(
        service: PhotoIngestionService,
        specimens: [Specimen],
        onOpenInTriage: @escaping (Specimen) -> Void
    ) {
        self.service = service
        self.specimens = specimens
        self.onOpenInTriage = onOpenInTriage
    }

    private var availableNeighborhoods: [String] {
        Array(Set(specimens.map(\.displayNeighborhood))).sorted()
    }

    private var availableBrands: [String] {
        Array(Set(specimens.compactMap(\.bikeBrand))).sorted()
    }

    private var availableOrigins: [String] {
        Array(Set(specimens.compactMap(\.bagOrigin))).sorted()
    }

    private var availableColors: [String] {
        Array(Set(specimens.compactMap(\.bagColor))).sorted()
    }

    private var filteredSpecimens: [Specimen] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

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
            if !selectedBikeBrand.isEmpty && specimen.bikeBrand != selectedBikeBrand {
                return false
            }
            if !selectedBagOrigin.isEmpty && specimen.bagOrigin != selectedBagOrigin {
                return false
            }
            if !selectedBagColor.isEmpty && specimen.bagColor != selectedBagColor {
                return false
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
                let haystack = [
                    specimen.slug,
                    specimen.displayNeighborhood,
                    specimen.bikeBrand,
                    specimen.bagOrigin,
                    specimen.bagType,
                    specimen.bagColor,
                    specimen.notes
                ]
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

    public var body: some View {
        VStack(spacing: 0) {
            filterToolbar
            Divider()

            if filteredSpecimens.isEmpty {
                ContentUnavailableView(
                    "No Matching Specimens",
                    systemImage: "photo.stack",
                    description: Text("Adjust Catalog filters or sync new photos from BikeBags.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch displayMode {
                case .grid:
                    gridView
                case .map:
                    mapView
                }
            }
        }
    }

    private var filterToolbar: some View {
        VStack(spacing: 8) {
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

                Picker(selection: $sortOrder) {
                    ForEach(CatalogSortOrder.allCases, id: \.self) { order in
                        Text(verbatim: "Sort: \(order.displayLabel)").tag(order)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .fixedSize()

                TextField("Search slug, notes, tags...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 160, maxWidth: 260)

                Spacer(minLength: 8)

                Text(verbatim: "\(filteredSpecimens.count) / \(specimens.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Button("Reset Filters") {
                    resetFilters()
                }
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

                    Picker(selection: $selectedBikeBrand) {
                        Text("All Brands").tag("")
                        ForEach(availableBrands, id: \.self) { brand in
                            Text(verbatim: service.taxonomy.label(for: brand, in: service.taxonomy.bikeBrand) ?? brand).tag(brand)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedBagOrigin) {
                        Text("All Origins").tag("")
                        ForEach(availableOrigins, id: \.self) { origin in
                            Text(verbatim: service.taxonomy.label(for: origin, in: service.taxonomy.bagOrigin) ?? origin).tag(origin)
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()

                    Picker(selection: $selectedBagColor) {
                        Text("All Colors").tag("")
                        ForEach(availableColors, id: \.self) { color in
                            Text(verbatim: service.taxonomy.label(for: color, in: service.taxonomy.bagColor) ?? color).tag(color)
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

    private var gridView: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 190, maximum: 230), spacing: 14)],
                spacing: 16
            ) {
                ForEach(filteredSpecimens) { specimen in
                    CatalogTileView(
                        specimen: specimen,
                        isSelected: selectedSpecimenID == specimen.id,
                        service: service
                    )
                    .onTapGesture(count: 2) {
                        onOpenInTriage(specimen)
                    }
                    .onTapGesture {
                        selectedSpecimenID = specimen.id
                    }
                }
            }
            .padding(16)
        }
        .onKeyPress(.return) {
            if let id = selectedSpecimenID,
               let match = filteredSpecimens.first(where: { $0.id == id }) {
                onOpenInTriage(match)
                return .handled
            }
            return .ignored
        }
    }

    private var mapView: some View {
        let mapped = filteredSpecimens.filter {
            $0.anchorLatitude != nil && $0.anchorLongitude != nil
        }

        return ZStack(alignment: .bottomLeading) {
            Map(position: $mapPosition, selection: $selectedSpecimenID) {
                ForEach(mapped) { specimen in
                    if let lat = specimen.anchorLatitude, let lon = specimen.anchorLongitude {
                        Annotation(
                            specimen.slug ?? specimen.displayNeighborhood,
                            coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)
                        ) {
                            Circle()
                                .fill(pinColor(for: specimen))
                                .frame(width: selectedSpecimenID == specimen.id ? 14 : 10, height: selectedSpecimenID == specimen.id ? 14 : 10)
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

            if let selectedID = selectedSpecimenID,
               let specimen = mapped.first(where: { $0.id == selectedID }) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: specimen.slug ?? specimen.capturedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.headline)
                        Text(verbatim: specimen.displayNeighborhood)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            if let origin = service.taxonomy.label(for: specimen.bagOrigin, in: service.taxonomy.bagOrigin) {
                                Text(verbatim: origin).font(.caption)
                            }
                            if let brand = service.taxonomy.label(for: specimen.bikeBrand, in: service.taxonomy.bikeBrand) {
                                Text(verbatim: brand).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button("Open in Triage") {
                        onOpenInTriage(specimen)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(16)
            }
        }
    }

    private func pinColor(for specimen: Specimen) -> Color {
        switch specimen.status {
        case .curated: return .green
        case .inbox: return .blue
        case .archived: return .gray
        }
    }

    private func resetFilters() {
        statusFilter = .all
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
    }
}

private struct CatalogTileView: View {
    let specimen: Specimen
    let isSelected: Bool
    let service: PhotoIngestionService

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
                .overlay(alignment: .topTrailing) {
                    if lowRes || specimen.hasMissingHero {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(6)
                    }
                }

            HStack {
                Text(verbatim: specimen.slug ?? specimen.capturedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(specimen.status.displayLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(verbatim: specimen.displayNeighborhood)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 4) {
                if let origin = service.taxonomy.label(for: specimen.bagOrigin, in: service.taxonomy.bagOrigin) {
                    Text(verbatim: origin)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                } else if let mlTop = service.bagMLPredictions[specimen.id]?.topCandidates.first {
                    let mlLabel = service.taxonomy.label(for: mlTop.label, in: service.taxonomy.bagOrigin) ?? mlTop.label
                    let pct = Int((mlTop.confidence * 100.0).rounded())
                    Text(verbatim: "ML: \(mlLabel) \(pct)%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                }
                if let brand = service.taxonomy.label(for: specimen.bikeBrand, in: service.taxonomy.bikeBrand) {
                    Text(verbatim: brand)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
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
