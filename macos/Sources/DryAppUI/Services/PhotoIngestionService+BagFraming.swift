import DryCore
import Foundation

/// Moves crops so the bag sits near the centre, once per photo (adr/0017).
///
/// The move uses the reviewed bag box. A photo is moved once: the log in
/// Application Support keeps the old crop, and a crop mz changes later is never
/// moved again.
extension PhotoIngestionService {
    struct BagCenteringLog: Codable {
        struct Entry: Codable {
            let from: [Double]
            let to: [Double]
            let at: Date
        }
        var version = 1
        var moved: [String: Entry] = [:]
    }

    public static func defaultBagCenteringLogURL() -> URL {
        DryModelContainer.appSupportDirectory().appendingPathComponent("bag-centering.json")
    }

    /// Centres the bag in every photo with a reviewed bag box that is not yet in the log.
    /// Returns the number of crops moved.
    @discardableResult
    public func centerBags(logURL: URL? = nil) -> Int {
        guard !reviewedTags.isEmpty else { return 0 }
        let url = logURL ?? Self.defaultBagCenteringLogURL()
        var log = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.iso.decode(BagCenteringLog.self, from: $0) }
            ?? BagCenteringLog()
        var seen = Set(log.moved.keys)

        var moved = 0
        for specimen in fetchAllSpecimens() {
            let key = specimen.id.uuidString
            guard !seen.contains(key),
                  let hero = specimen.heroCapture,
                  let bag = reviewedTags[specimen.id]?.bagBox(forHero: hero.localIdentifier) else { continue }
            seen.insert(key)
            let crop = specimen.framing.crop
            guard specimen.rotationDegrees == 0,
                  let target = BagFraming.recentered(
                      crop: crop,
                      bag: bag,
                      imageWidth: Double(max(hero.orientedPixelWidth, 1)),
                      imageHeight: Double(max(hero.orientedPixelHeight, 1))
                  ) else { continue }
            log.moved[key] = .init(
                from: [crop.x, crop.y, crop.width, crop.height],
                to: [target.x, target.y, target.width, target.height],
                at: Date()
            )
            updateFraming(
                FramingState(crop: target, rotationDegrees: 0, aspectRatio: .fourByFive),
                for: specimen,
                recordUndoEntry: false
            )
            moved += 1
        }

        // Photos checked and left alone go in the log too, so a later review never moves them.
        for key in seen where log.moved[key] == nil {
            log.moved[key] = .init(from: [], to: [], at: Date())
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.iso.encode(log).write(to: url, options: .atomic)
        } catch {
            Self.logger.error("Bag centring log unwritable: \(error.localizedDescription, privacy: .public)")
        }
        if moved > 0 {
            Self.logger.info("Centred the bag in \(moved, privacy: .public) crops")
        }
        return moved
    }
}

private extension JSONEncoder {
    static var iso: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
