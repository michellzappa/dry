import CoreLocation
import DryCore
import Foundation
import Observation
import os
import Photos
import SwiftData

/// Curation fields of one Specimen before an edit, restored by undo.
struct UndoSnapshot {
    let specimenID: UUID
    let statusRaw: String
    let heroCaptureId: String?
    let slug: String?
    let curatedAt: Date?
    let cropX: Double
    let cropY: Double
    let cropWidth: Double
    let cropHeight: Double
    let rotationDegrees: Double
    let aspectRatioRaw: String
    let bikeBrand: String?
    let bagOrigin: String?
    let bagType: String?
    let bagColor: String?
    let integrityRaw: String?
    let bikeStateRaw: String?
    let saddleFacingRaw: String?
    let wasAutoAcceptedBagOrigin: Bool
}

/// One undo step: every Specimen one edit touched.
struct UndoBatch {
    let description: String
    let snapshots: [UndoSnapshot]
}

// Curation edits (status, tags, framing, split and merge) and their undo stack.
extension PhotoIngestionService {
    // MARK: - Curation edits

    public func selectHero(captureId: String, for specimen: Specimen) {
        guard specimen.heroCaptureId != captureId else { return }
        recordUndo("Pick Hero Capture", for: specimen)
        specimen.heroCaptureId = captureId
        if let hero = specimen.heroCapture {
            let centered = NormalizedRect.centeredAspectCrop(
                imageWidth: Double(max(hero.orientedPixelWidth, 1)),
                imageHeight: Double(max(hero.orientedPixelHeight, 1)),
                aspectRatio: .fourByFive
            )
            specimen.framing = FramingState(
                crop: centered,
                rotationDegrees: specimen.rotationDegrees,
                aspectRatio: .fourByFive
            )
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func updateFraming(_ framing: FramingState, for specimen: Specimen, recordUndoEntry: Bool = true) {
        let imgW = Double(max(specimen.heroCapture?.orientedPixelWidth ?? 1, 1))
        let imgH = Double(max(specimen.heroCapture?.orientedPixelHeight ?? 1, 1))
        let lockedCrop = framing.crop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
        let locked = FramingState(
            crop: lockedCrop,
            rotationDegrees: framing.rotationDegrees,
            aspectRatio: .fourByFive
        )
        guard specimen.framing != locked else { return }
        if recordUndoEntry {
            recordUndo("Adjust Framing", for: specimen)
        }
        specimen.framing = locked
        persistAndBackup()
        syncGeneration += 1
    }

    public func resetFraming(for specimen: Specimen) {
        guard let hero = specimen.heroCapture else { return }
        recordUndo("Reset Framing", for: specimen)
        let centered = NormalizedRect.centeredAspectCrop(
            imageWidth: Double(max(hero.orientedPixelWidth, 1)),
            imageHeight: Double(max(hero.orientedPixelHeight, 1)),
            aspectRatio: .fourByFive
        )
        specimen.framing = FramingState(
            crop: centered,
            rotationDegrees: 0.0,
            aspectRatio: .fourByFive
        )
        persistAndBackup()
        syncGeneration += 1
    }

    public func effectiveTags(for specimen: Specimen) -> EffectiveSpecimenTags {
        WebPlateBuilder.resolveEffectiveTags(
            specimen: specimen,
            prediction: bagMLPredictions[specimen.id],
            colorPrediction: bagMLColorPredictions[specimen.id],
            bikeBrandPrediction: bagMLBikeBrandPredictions[specimen.id],
            bikeBrandConfidence: bagMLBikeBrandDetails[specimen.id]?.confidence,
            ocrTokens: bagMLOCRTokens[specimen.id] ?? [],
            isAutoAcceptedOrigin: autoAcceptedBagOriginIDs.contains(specimen.id)
        )
    }

    public func setStatus(_ status: SpecimenStatus, for specimen: Specimen) {
        setStatus(status, for: [specimen])
    }

    public func setStatus(_ status: SpecimenStatus, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter { $0.status != status }
        guard !targets.isEmpty else { return }

        recordUndo("Set Status \(status.displayLabel)", for: targets)
        let now = Date()
        var existingSlugs = (status == .curated) ? Set(fetchAllSpecimens().compactMap(\.slug)) : []
        for specimen in targets {
            specimen.status = status
            if status == .curated {
                if specimen.slug == nil {
                    let allocated = SlugAllocator.nextSlug(existingSlugs: existingSlugs)
                    existingSlugs.insert(allocated)
                    specimen.slug = allocated
                }
                if specimen.curatedAt == nil {
                    specimen.curatedAt = now
                }
            }
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func setBagOrigin(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bagOrigin) != normalized || autoAcceptedBagOriginIDs.contains($0.id)
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bag Origin" : "Set Bag Origin", for: targets)
        for specimen in targets {
            specimen.bagOrigin = normalized
            autoAcceptedBagOriginIDs.remove(specimen.id)
        }
        persistAndBackup()
        syncGeneration += 1
        guard enableBagML else { return }

        scheduleBagMLRecompute()
        if targets.count == 1, let single = targets.first {
            Task { @MainActor [weak self] in
                await self?.ensureBagMLPrediction(for: single)
            }
        }
    }

    public func setBagColor(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bagColor) != normalized
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bag Color" : "Set Bag Color", for: targets)
        for specimen in targets {
            specimen.bagColor = normalized
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func setBagType(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bagType) != normalized
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bag Type" : "Set Bag Type", for: targets)
        for specimen in targets {
            specimen.bagType = normalized
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setIntegrity(_ value: BagIntegrity?, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter {
            $0.integrity != value
        }
        guard !targets.isEmpty else { return }

        recordUndo(value == nil ? "Clear Integrity" : "Set Integrity", for: targets)
        for specimen in targets {
            specimen.integrity = value
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setBikeState(_ value: BikeState?, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter {
            $0.bikeState != value
        }
        guard !targets.isEmpty else { return }

        recordUndo(value == nil ? "Clear Bike State" : "Set Bike State", for: targets)
        for specimen in targets {
            specimen.bikeState = value
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setSaddleFacing(_ value: SaddleFacing?, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens).filter {
            $0.saddleFacing != value
        }
        guard !targets.isEmpty else { return }

        recordUndo(value == nil ? "Clear Saddle Facing" : "Set Saddle Facing", for: targets)
        for specimen in targets {
            specimen.saddleFacing = value
        }
        persistAndBackup()
        syncGeneration += 1
    }

    public func setBikeBrand(_ value: String?, for specimens: [Specimen]) {
        let normalized = normalizedOptional(value)
        let targets = uniqueSpecimens(specimens).filter {
            normalizedOptional($0.bikeBrand) != normalized
        }
        guard !targets.isEmpty else { return }

        recordUndo(normalized == nil ? "Clear Bike Brand" : "Set Bike Brand", for: targets)
        for specimen in targets {
            specimen.bikeBrand = normalized
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    @discardableResult
    public func confirmModelTags(for specimens: [Specimen], fields: ConfirmMLFields = .all) -> Int {
        var planned: [(
            specimen: Specimen,
            tags: EffectiveSpecimenTags,
            confirmOrigin: Bool,
            confirmColor: Bool,
            confirmBrand: Bool
        )] = []

        for specimen in uniqueSpecimens(specimens) {
            let tags = effectiveTags(for: specimen)
            let confirmOrigin = fields.contains(.bagOrigin)
                && tags.bagOriginSource == .model
                && normalizedOptional(tags.bagOrigin) != nil
            let confirmColor = fields.contains(.bagColor)
                && tags.bagColorSource == .model
                && normalizedOptional(tags.bagColor) != nil
            let confirmBrand = fields.contains(.bikeBrand)
                && tags.bikeBrandSource == .model
                && normalizedOptional(tags.bikeBrand) != nil

            if confirmOrigin || confirmColor || confirmBrand {
                planned.append((specimen, tags, confirmOrigin, confirmColor, confirmBrand))
            }
        }

        guard !planned.isEmpty else { return 0 }

        recordUndo("Confirm ML Tags", for: planned.map(\.specimen))
        for item in planned {
            if item.confirmOrigin, let origin = normalizedOptional(item.tags.bagOrigin) {
                item.specimen.bagOrigin = origin
                autoAcceptedBagOriginIDs.remove(item.specimen.id)
            }
            if item.confirmColor, let color = normalizedOptional(item.tags.bagColor) {
                item.specimen.bagColor = color
            }
            if item.confirmBrand, let brand = normalizedOptional(item.tags.bikeBrand) {
                item.specimen.bikeBrand = brand
            }
        }

        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
        return planned.count
    }

    func normalizedOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    func uniqueSpecimens(_ specimens: [Specimen]) -> [Specimen] {
        var seen = Set<UUID>()
        var result: [Specimen] = []
        result.reserveCapacity(specimens.count)
        for specimen in specimens {
            if seen.insert(specimen.id).inserted {
                result.append(specimen)
            }
        }
        return result
    }

    public func setNeighborhoodOverride(_ value: String?, for specimen: Specimen) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        specimen.neighborhoodOverride = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if specimen.neighborhoodOverride != nil {
            specimen.geoStatus = .manualOverride
        } else if let anchor = specimen.anchorCapture,
                  let geo = geoResolver?.resolve(latitude: anchor.latitude, longitude: anchor.longitude) {
            specimen.applyGeoResolution(geo)
        }
        persistAndBackup()
        syncGeneration += 1
    }

    @discardableResult
    public func splitCapture(_ capture: Capture, from specimen: Specimen) -> Specimen? {
        guard specimen.captures.count > 1 else { return nil }

        specimen.captures.removeAll { $0.localIdentifier == capture.localIdentifier }
        specimen.clusterLocked = true
        if specimen.heroCaptureId == capture.localIdentifier {
            specimen.heroCaptureId = specimen.sortedCaptures.first?.localIdentifier
        }
        if let earliest = specimen.sortedCaptures.first?.creationDate {
            specimen.capturedAt = earliest
        }

        let initialCrop = NormalizedRect.centeredAspectCrop(
            imageWidth: Double(max(capture.orientedPixelWidth, 1)),
            imageHeight: Double(max(capture.orientedPixelHeight, 1)),
            aspectRatio: .fourByFive
        )
        let splitSpecimen = Specimen(
            status: .inbox,
            capturedAt: capture.creationDate,
            heroCaptureId: capture.localIdentifier,
            clusterLocked: true,
            cropX: initialCrop.x,
            cropY: initialCrop.y,
            cropWidth: initialCrop.width,
            cropHeight: initialCrop.height,
            rotationDegrees: 0.0,
            aspectRatio: .fourByFive
        )
        if let geo = geoResolver?.resolve(latitude: capture.latitude, longitude: capture.longitude) {
            splitSpecimen.applyGeoResolution(geo)
        }

        modelContext.insert(splitSpecimen)
        capture.specimen = splitSpecimen
        splitSpecimen.captures.append(capture)

        // Clear undo snapshots tied to mutated cluster topology.
        undoStack.removeAll()
        redoStack.removeAll()

        persistAndBackup()
        syncGeneration += 1
        return splitSpecimen
    }

    public func mergeSpecimen(_ source: Specimen, into target: Specimen) {
        guard source.id != target.id else { return }

        let movingCaptures = source.captures
        source.captures.removeAll()

        for capture in movingCaptures {
            capture.specimen = target
            if !target.captures.contains(where: { $0.localIdentifier == capture.localIdentifier }) {
                target.captures.append(capture)
            }
        }

        target.clusterLocked = true
        if let earliest = target.sortedCaptures.first?.creationDate {
            target.capturedAt = earliest
        }
        if target.heroCaptureId == nil {
            target.heroCaptureId = target.sortedCaptures.first?.localIdentifier
        }

        // Persist capture reassignment before deleting empty source (.nullify safe).
        do {
            try modelContext.save()
        } catch {
            errorMessage = "Merge save failed: \(error.localizedDescription)"
            return
        }

        modelContext.delete(source)
        undoStack.removeAll()
        redoStack.removeAll()

        persistAndBackup()
        syncGeneration += 1
    }

    public func undo() {
        guard let batch = undoStack.popLast() else { return }
        var redoSnapshots: [UndoSnapshot] = []
        redoSnapshots.reserveCapacity(batch.snapshots.count)
        for snapshot in batch.snapshots {
            guard let specimen = fetchSpecimen(id: snapshot.specimenID) else { continue }
            redoSnapshots.append(makeSnapshot(from: specimen))
            applySnapshot(snapshot, to: specimen)
        }
        if !redoSnapshots.isEmpty {
            redoStack.append(UndoBatch(description: batch.description, snapshots: redoSnapshots))
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func redo() {
        guard let batch = redoStack.popLast() else { return }
        var undoSnapshots: [UndoSnapshot] = []
        undoSnapshots.reserveCapacity(batch.snapshots.count)
        for snapshot in batch.snapshots {
            guard let specimen = fetchSpecimen(id: snapshot.specimenID) else { continue }
            undoSnapshots.append(makeSnapshot(from: specimen))
            applySnapshot(snapshot, to: specimen)
        }
        if !undoSnapshots.isEmpty {
            undoStack.append(UndoBatch(description: batch.description, snapshots: undoSnapshots))
        }
        persistAndBackup()
        if enableBagML {
            scheduleBagMLRecompute()
        }
        syncGeneration += 1
    }

    public func saveAndBackup() {
        backupDebounceTask?.cancel()
        backupDebounceTask = nil
        do {
            try modelContext.save()
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
        writeBackupAndStatusNow()
        scheduleLivePublish()
    }

    public func customValues(for keyPath: KeyPath<Specimen, String?>) -> [String] {
        let specimens = fetchAllSpecimens()
        return specimens.compactMap { $0[keyPath: keyPath] }
    }

    public func refreshGeoForAllSpecimens() {
        guard let geoResolver else { return }
        let specimens = fetchAllSpecimens()
        for specimen in specimens where specimen.geoStatus != .manualOverride {
            if let anchor = specimen.anchorCapture {
                specimen.applyGeoResolution(
                    geoResolver.resolve(latitude: anchor.latitude, longitude: anchor.longitude)
                )
            }
        }
        persistAndBackup()
        syncGeneration += 1
    }

    func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }


    func recordUndo(_ description: String, for specimen: Specimen) {
        recordUndo(description, for: [specimen])
    }

    func recordUndo(_ description: String, for specimens: [Specimen]) {
        let targets = uniqueSpecimens(specimens)
        guard !targets.isEmpty else { return }
        let snapshots = targets.map { makeSnapshot(from: $0) }
        undoStack.append(UndoBatch(description: description, snapshots: snapshots))
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    func makeSnapshot(from specimen: Specimen) -> UndoSnapshot {
        UndoSnapshot(
            specimenID: specimen.id,
            statusRaw: specimen.statusRaw,
            heroCaptureId: specimen.heroCaptureId,
            slug: specimen.slug,
            curatedAt: specimen.curatedAt,
            cropX: specimen.cropX,
            cropY: specimen.cropY,
            cropWidth: specimen.cropWidth,
            cropHeight: specimen.cropHeight,
            rotationDegrees: specimen.rotationDegrees,
            aspectRatioRaw: specimen.aspectRatioRaw,
            bikeBrand: specimen.bikeBrand,
            bagOrigin: specimen.bagOrigin,
            bagType: specimen.bagType,
            bagColor: specimen.bagColor,
            integrityRaw: specimen.integrityRaw,
            bikeStateRaw: specimen.bikeStateRaw,
            saddleFacingRaw: specimen.saddleFacingRaw,
            wasAutoAcceptedBagOrigin: autoAcceptedBagOriginIDs.contains(specimen.id)
        )
    }

    func applySnapshot(_ snapshot: UndoSnapshot, to specimen: Specimen) {
        specimen.statusRaw = snapshot.statusRaw
        specimen.heroCaptureId = snapshot.heroCaptureId
        specimen.slug = snapshot.slug
        specimen.curatedAt = snapshot.curatedAt
        specimen.cropX = snapshot.cropX
        specimen.cropY = snapshot.cropY
        specimen.cropWidth = snapshot.cropWidth
        specimen.cropHeight = snapshot.cropHeight
        specimen.rotationDegrees = snapshot.rotationDegrees
        specimen.aspectRatioRaw = snapshot.aspectRatioRaw
        specimen.bikeBrand = snapshot.bikeBrand
        specimen.bagOrigin = snapshot.bagOrigin
        specimen.bagType = snapshot.bagType
        specimen.bagColor = snapshot.bagColor
        specimen.integrityRaw = snapshot.integrityRaw
        specimen.bikeStateRaw = snapshot.bikeStateRaw
        specimen.saddleFacingRaw = snapshot.saddleFacingRaw
        if snapshot.wasAutoAcceptedBagOrigin {
            autoAcceptedBagOriginIDs.insert(specimen.id)
        } else {
            autoAcceptedBagOriginIDs.remove(specimen.id)
        }
    }
}
