import Foundation

/// Errors thrown while loading or parsing Amsterdam administrative GeoJSON.
public enum AmsterdamGeoResolverError: Error, LocalizedError {
    case resourceNotFound
    case invalidGeoJSON(String)

    public var errorDescription: String? {
        switch self {
        case .resourceNotFound:
            return "Bundled amsterdam-buurten.geojson resource was not found."
        case .invalidGeoJSON(let detail):
            return "Invalid Amsterdam GeoJSON: \(detail)"
        }
    }
}

/// Offline point-in-polygon resolver for Gemeente Amsterdam Buurt, Wijk, and Stadsdeel boundaries.
public final class AmsterdamGeoResolver: Sendable {
    private struct Point: Sendable {
        let lon: Double
        let lat: Double
    }

    private struct BoundingBox: Sendable {
        let minLon: Double
        let minLat: Double
        let maxLon: Double
        let maxLat: Double

        func contains(lon: Double, lat: Double) -> Bool {
            lon >= minLon && lon <= maxLon && lat >= minLat && lat <= maxLat
        }
    }

    private struct IndexedPolygon: Sendable {
        let bbox: BoundingBox
        let exterior: [Point]
        let holes: [[Point]]

        func contains(lon: Double, lat: Double) -> Bool {
            guard bbox.contains(lon: lon, lat: lat) else { return false }
            guard AmsterdamGeoResolver.pointInRing(lon: lon, lat: lat, ring: exterior) else {
                return false
            }
            for hole in holes where AmsterdamGeoResolver.pointInRing(lon: lon, lat: lat, ring: hole) {
                return false
            }
            return true
        }
    }

    private struct IndexedFeature: Sendable {
        let bbox: BoundingBox
        let polygons: [IndexedPolygon]
        let centroid: GPSCoarsener.Coordinates
        let buurtCode: String?
        let buurtName: String?
        let wijkCode: String?
        let wijkName: String?
        let stadsdeelCode: String?
        let stadsdeelName: String?

        func contains(lon: Double, lat: Double) -> Bool {
            guard bbox.contains(lon: lon, lat: lat) else { return false }
            return polygons.contains { $0.contains(lon: lon, lat: lat) }
        }
    }

    private struct GeoJSONCollection: Decodable {
        let type: String
        let features: [GeoJSONFeature]
    }

    private struct GeoJSONFeature: Decodable {
        let properties: GeoJSONProperties
        let geometry: GeoJSONGeometry
    }

    private struct GeoJSONProperties: Decodable {
        let buurtCode: String?
        let buurtName: String?
        let wijkCode: String?
        let wijkName: String?
        let stadsdeelCode: String?
        let stadsdeelName: String?
    }

    private enum GeoJSONGeometry: Decodable {
        case polygon([[[Double]]])
        case multiPolygon([[[[Double]]]])

        private enum CodingKeys: String, CodingKey {
            case type
            case coordinates
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let type = try container.decode(String.self, forKey: .type)
            switch type {
            case "Polygon":
                let coords = try container.decode([[[Double]]].self, forKey: .coordinates)
                self = .polygon(coords)
            case "MultiPolygon":
                let coords = try container.decode([[[[Double]]]].self, forKey: .coordinates)
                self = .multiPolygon(coords)
            default:
                throw AmsterdamGeoResolverError.invalidGeoJSON("Unsupported geometry type: \(type)")
            }
        }
    }

    private let features: [IndexedFeature]

    public static func loadBundled() throws -> AmsterdamGeoResolver {
        guard let url = Bundle.module.url(
            forResource: "amsterdam-buurten",
            withExtension: "geojson"
        ) else {
            throw AmsterdamGeoResolverError.resourceNotFound
        }
        let data = try Data(contentsOf: url)
        return try AmsterdamGeoResolver(geoJSONData: data)
    }

    public init(geoJSONData: Data) throws {
        let collection = try JSONDecoder().decode(GeoJSONCollection.self, from: geoJSONData)
        guard collection.type == "FeatureCollection" else {
            throw AmsterdamGeoResolverError.invalidGeoJSON("Expected FeatureCollection")
        }

        var indexed: [IndexedFeature] = []
        indexed.reserveCapacity(collection.features.count)

        for feature in collection.features {
            let rawPolygons: [[[[Double]]]]
            switch feature.geometry {
            case .polygon(let rings):
                rawPolygons = [rings]
            case .multiPolygon(let polys):
                rawPolygons = polys
            }

            var polygons: [IndexedPolygon] = []
            for rawRings in rawPolygons {
                guard let rawExterior = rawRings.first else { continue }
                let exterior = rawExterior.compactMap(Self.makePoint)
                guard exterior.count >= 4, let polyBox = Self.boundingBox(for: exterior) else {
                    continue
                }
                let holes = rawRings.dropFirst().compactMap { rawHole -> [Point]? in
                    let pts = rawHole.compactMap(Self.makePoint)
                    return pts.count >= 4 ? pts : nil
                }
                polygons.append(IndexedPolygon(bbox: polyBox, exterior: exterior, holes: holes))
            }

            guard let featureBox = Self.combineBoundingBoxes(polygons.map(\.bbox)) else {
                continue
            }

            let centroid = Self.computeCentroid(polygons: polygons, fallbackBox: featureBox)

            indexed.append(
                IndexedFeature(
                    bbox: featureBox,
                    polygons: polygons,
                    centroid: centroid,
                    buurtCode: feature.properties.buurtCode,
                    buurtName: feature.properties.buurtName,
                    wijkCode: feature.properties.wijkCode,
                    wijkName: feature.properties.wijkName,
                    stadsdeelCode: feature.properties.stadsdeelCode,
                    stadsdeelName: feature.properties.stadsdeelName
                )
            )
        }

        self.features = indexed
    }

    public var featureCount: Int {
        features.count
    }

    /// Returns a deterministic representative coordinate for the specified Buurt code.
    public func centroid(forBuurtCode code: String?) -> GPSCoarsener.Coordinates? {
        guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty else {
            return nil
        }
        return features.first { $0.buurtCode == code }?.centroid
    }

    /// Resolves WGS84 coordinates to a Buurt, Wijk, and Stadsdeel.
    public func resolve(latitude: Double?, longitude: Double?) -> GeoResolution {
        guard let latitude, let longitude else {
            return GeoResolution(status: .missingCoordinates)
        }

        for feature in features where feature.contains(lon: longitude, lat: latitude) {
            return GeoResolution(
                status: .resolved,
                buurtCode: feature.buurtCode,
                buurtName: feature.buurtName,
                wijkCode: feature.wijkCode,
                wijkName: feature.wijkName,
                stadsdeelCode: feature.stadsdeelCode,
                stadsdeelName: feature.stadsdeelName
            )
        }

        return GeoResolution(status: .outsideAmsterdam)
    }

    private static func makePoint(_ coord: [Double]) -> Point? {
        guard coord.count >= 2 else { return nil }
        return Point(lon: coord[0], lat: coord[1])
    }

    private static func boundingBox(for points: [Point]) -> BoundingBox? {
        guard let first = points.first else { return nil }
        var minLon = first.lon
        var maxLon = first.lon
        var minLat = first.lat
        var maxLat = first.lat

        for point in points.dropFirst() {
            if point.lon < minLon { minLon = point.lon }
            if point.lon > maxLon { maxLon = point.lon }
            if point.lat < minLat { minLat = point.lat }
            if point.lat > maxLat { maxLat = point.lat }
        }

        return BoundingBox(minLon: minLon, minLat: minLat, maxLon: maxLon, maxLat: maxLat)
    }

    private static func combineBoundingBoxes(_ boxes: [BoundingBox]) -> BoundingBox? {
        guard let first = boxes.first else { return nil }
        var minLon = first.minLon
        var minLat = first.minLat
        var maxLon = first.maxLon
        var maxLat = first.maxLat

        for box in boxes.dropFirst() {
            if box.minLon < minLon { minLon = box.minLon }
            if box.minLat < minLat { minLat = box.minLat }
            if box.maxLon > maxLon { maxLon = box.maxLon }
            if box.maxLat > maxLat { maxLat = box.maxLat }
        }

        return BoundingBox(minLon: minLon, minLat: minLat, maxLon: maxLon, maxLat: maxLat)
    }

    private static func computeCentroid(
        polygons: [IndexedPolygon],
        fallbackBox: BoundingBox
    ) -> GPSCoarsener.Coordinates {
        if let firstPoly = polygons.first, !firstPoly.exterior.isEmpty {
            var sumLon = 0.0
            var sumLat = 0.0
            for point in firstPoly.exterior {
                sumLon += point.lon
                sumLat += point.lat
            }
            let avgLon = sumLon / Double(firstPoly.exterior.count)
            let avgLat = sumLat / Double(firstPoly.exterior.count)
            if firstPoly.contains(lon: avgLon, lat: avgLat) {
                return GPSCoarsener.Coordinates(
                    latitude: (avgLat * 1_000_000).rounded() / 1_000_000,
                    longitude: (avgLon * 1_000_000).rounded() / 1_000_000
                )
            }
        }

        let centerLat = (fallbackBox.minLat + fallbackBox.maxLat) / 2.0
        let centerLon = (fallbackBox.minLon + fallbackBox.maxLon) / 2.0
        return GPSCoarsener.Coordinates(
            latitude: (centerLat * 1_000_000).rounded() / 1_000_000,
            longitude: (centerLon * 1_000_000).rounded() / 1_000_000
        )
    }

    private static func pointInRing(lon: Double, lat: Double, ring: [Point]) -> Bool {
        guard ring.count >= 4 else { return false }
        var inside = false
        var previous = ring[ring.count - 1]

        for current in ring {
            let intersects =
                (current.lat > lat) != (previous.lat > lat) &&
                lon < ((previous.lon - current.lon) * (lat - current.lat)) / (previous.lat - current.lat) + current.lon
            if intersects {
                inside.toggle()
            }
            previous = current
        }

        return inside
    }
}
