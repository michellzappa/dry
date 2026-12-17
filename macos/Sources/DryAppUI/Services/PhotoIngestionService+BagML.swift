import CoreLocation
import DryCore
import Foundation
import Observation
import os
import Photos
import SwiftData

// On-device Bag ML: feature scans, prediction recompute, auto-accept, and duplicate groups.
extension PhotoIngestionService {
    // MARK: - On-Device Trainable Bag ML

    public func recomputeBagMLPredictions() {
        recomputeBagMLPredictions(includeHeavyGeometry: true)
    }

    func recomputeBagMLPredictions(includeHeavyGeometry: Bool) {
        guard enableBagML else { return }
        let specimens = fetchAllSpecimens()
        let cached = bagMLService.allCachedRecords()
        let built = buildBagMLRecomputeInput(
            specimens: specimens,
            cached: cached,
            includeHeavyGeometry: includeHeavyGeometry
        )
        let output = Self.computeBagMLSnapshot(built.input)
        applyBagMLRecomputeOutput(
            output,
            embeddingsKey: built.embeddingsKey,
            duplicatesKey: built.duplicatesKey
        )
    }

    func scheduleBagMLRecompute(immediate: Bool = false) {
        guard enableBagML else { return }
        if recomputeDebounceDuration == .zero {
            recomputeBagMLPredictions(includeHeavyGeometry: true)
            return
        }

        bagMLRecomputeGeneration += 1
        let gen = bagMLRecomputeGeneration
        bagMLRecomputeTask?.cancel()
        let delay = immediate ? .zero : recomputeDebounceDuration

        bagMLRecomputeTask = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self, self.bagMLRecomputeGeneration == gen else { return }
            self.bagMLRecomputeTask = nil

            let specimens = self.fetchAllSpecimens()
            let cached = self.bagMLService.allCachedRecords()
            let built = self.buildBagMLRecomputeInput(
                specimens: specimens,
                cached: cached,
                includeHeavyGeometry: true
            )
            let input = built.input
            let output = await Task.detached(priority: .userInitiated) {
                Self.computeBagMLSnapshot(input)
            }.value

            guard !Task.isCancelled, self.bagMLRecomputeGeneration == gen else { return }
            self.applyBagMLRecomputeOutput(
                output,
                embeddingsKey: built.embeddingsKey,
                duplicatesKey: built.duplicatesKey
            )
        }
    }

    func buildBagMLRecomputeInput(
        specimens: [Specimen],
        cached: [UUID: BagMLFeatureRecord],
        includeHeavyGeometry: Bool
    ) -> (input: BagMLRecomputeInput, embeddingsKey: String, duplicatesKey: String) {
        var labeled: [(label: String, record: BagMLFeatureRecord)] = []
        var labeledBagColors: [(label: String, record: BagMLFeatureRecord)] = []
        var labeledBikeBrands: [(label: String, record: BagMLFeatureRecord)] = []
        var labeledSaddleFacings: [(label: String, record: BagMLFeatureRecord)] = []
        var customLabelsSet = Set<String>()
        var dupCandidates: [BagMLDuplicateCandidate] = []
        var candidateSignatureParts: [String] = []

        for specimen in specimens {
            if let record = cached[specimen.id] {
                if let color = specimen.bagColor?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !color.isEmpty {
                    labeledBagColors.append((color, record))
                }
                if let brand = specimen.bikeBrand?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !brand.isEmpty {
                    labeledBikeBrands.append((brand, record))
                }
                if let facing = specimen.saddleFacingRaw?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !facing.isEmpty {
                    labeledSaddleFacings.append((facing, record))
                }
            }
            if specimen.status != .archived && !(specimen.heroCapture?.missingFromPhotos ?? true) {
                dupCandidates.append(
                    BagMLDuplicateCandidate(
                        id: specimen.id,
                        capturedAt: specimen.capturedAt,
                        latitude: specimen.anchorLatitude,
                        longitude: specimen.anchorLongitude,
                        bagColor: specimen.bagColor,
                        bikeBrand: specimen.bikeBrand,
                        bagOrigin: specimen.bagOrigin
                    )
                )
                let latStr = specimen.anchorLatitude.map { String(format: "%.5f", $0) } ?? ""
                let lonStr = specimen.anchorLongitude.map { String(format: "%.5f", $0) } ?? ""
                candidateSignatureParts.append(
                    "\(specimen.id.uuidString):\(specimen.bagColor ?? ""):\(specimen.bikeBrand ?? ""):\(specimen.bagOrigin ?? ""):\(latStr):\(lonStr)"
                )
            }
            guard let raw = specimen.bagOrigin?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else {
                continue
            }
            customLabelsSet.insert(raw)
            if autoAcceptedBagOriginIDs.contains(specimen.id) { continue }
            if let record = cached[specimen.id] {
                labeled.append((raw, record))
            }
        }

        let customLabels = Array(customLabelsSet).sorted()
        let embeddingsKey = cached
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .map { "\($0.key.uuidString):\($0.value.imageFingerprint):\($0.value.fullFeatureVector.count)" }
            .joined(separator: "|")
        let activeIDsKey = candidateSignatureParts
            .sorted()
            .joined(separator: "|")
        let dismissedKey = dismissedDuplicatePairKeys.sorted().joined(separator: ",")
        let duplicatesKey = "\(embeddingsKey)#\(activeIDsKey)#\(dismissedKey)"

        let needEmbeddings = includeHeavyGeometry && !cached.isEmpty
            && (embeddingsKey != lastEmbeddingRecordsKey || bagMLEmbeddings2D.isEmpty)
        let needDuplicates = includeHeavyGeometry
            && (duplicatesKey != lastDuplicatesKey)

        let input = BagMLRecomputeInput(
            recordsByID: cached,
            labeled: labeled,
            labeledBagColors: labeledBagColors,
            labeledBikeBrands: labeledBikeBrands,
            labeledSaddleFacings: labeledSaddleFacings,
            customLabels: customLabels,
            dupCandidates: dupCandidates,
            dismissedPairKeys: dismissedDuplicatePairKeys,
            needEmbeddings: needEmbeddings,
            needDuplicates: needDuplicates
        )
        return (input, embeddingsKey, duplicatesKey)
    }

    nonisolated static func computeBagMLSnapshot(_ input: BagMLRecomputeInput) -> BagMLRecomputeOutput {
        let evaluation = BagMLClassifier.evaluateLeaveOneOut(
            labeled: input.labeled,
            customLabels: input.customLabels
        )

        var nextPredictions: [UUID: BagMLPrediction] = [:]
        var nextColorPredictions: [UUID: BagMLColorPrediction] = [:]
        var nextBikeBrandPredictions: [UUID: String] = [:]
        var nextBikeBrandDetails: [UUID: BagMLBikeBrandPrediction] = [:]
        var nextSaddleFacingPredictions: [UUID: String] = [:]
        var nextSaddleFacingDetails: [UUID: BagMLSaddleFacingPrediction] = [:]
        var nextOCRTokens: [UUID: [String]] = [:]
        nextPredictions.reserveCapacity(input.recordsByID.count)
        nextOCRTokens.reserveCapacity(input.recordsByID.count)

        for (specimenID, record) in input.recordsByID {
            nextOCRTokens[specimenID] = record.ocrTokens
            nextPredictions[specimenID] = BagMLClassifier.predict(
                target: record,
                trainingSet: input.labeled,
                customLabels: input.customLabels,
                excludeSpecimenID: specimenID
            )
            if let colorPred = BagMLClassifier.predictBagColor(
                from: record.colorHistogram,
                labeledBagColors: input.labeledBagColors,
                excludeSpecimenID: specimenID
            ) {
                nextColorPredictions[specimenID] = colorPred
            }
            if let brandDetail = BagMLClassifier.predictBikeBrandWithConfidence(
                target: record,
                labeledBikeBrands: input.labeledBikeBrands,
                excludeSpecimenID: specimenID
            ) {
                nextBikeBrandDetails[specimenID] = brandDetail
                if brandDetail.meetsPublishThreshold {
                    nextBikeBrandPredictions[specimenID] = brandDetail.brandID
                }
            }
            if let facingDetail = BagMLClassifier.predictSaddleFacingWithConfidence(
                target: record,
                labeledSaddleFacings: input.labeledSaddleFacings,
                excludeSpecimenID: specimenID
            ) {
                nextSaddleFacingDetails[specimenID] = facingDetail
                if facingDetail.meetsPublishThreshold {
                    nextSaddleFacingPredictions[specimenID] = facingDetail.facingID
                }
            }
        }

        let embeddings2D: [UUID: (x: Double, y: Double)]? = input.needEmbeddings
            ? BagMLClassifier.projectEmbeddings2D(records: Array(input.recordsByID.values))
            : nil
        let duplicateSuspects: [BagMLDuplicatePair]?
        let duplicateGroups: [BagMLDuplicateGroup]?
        if input.needDuplicates {
            let rawPairs = BagMLClassifier.findDuplicatePairs(
                candidates: input.dupCandidates,
                records: input.recordsByID,
                dismissedPairKeys: input.dismissedPairKeys,
                limit: 250
            )
            var capturedAtByID: [UUID: Date] = [:]
            capturedAtByID.reserveCapacity(input.dupCandidates.count)
            for candidate in input.dupCandidates {
                capturedAtByID[candidate.id] = candidate.capturedAt
            }
            duplicateGroups = BagMLClassifier.groupDuplicatePairs(
                pairs: rawPairs,
                capturedAtByID: capturedAtByID,
                limit: 80
            )
            duplicateSuspects = Array(rawPairs.prefix(80))
        } else {
            duplicateSuspects = nil
            duplicateGroups = nil
        }

        return BagMLRecomputeOutput(
            evaluation: evaluation,
            predictions: nextPredictions,
            colorPredictions: nextColorPredictions,
            bikeBrandPredictions: nextBikeBrandPredictions,
            bikeBrandDetails: nextBikeBrandDetails,
            saddleFacingPredictions: nextSaddleFacingPredictions,
            saddleFacingDetails: nextSaddleFacingDetails,
            ocrTokens: nextOCRTokens,
            embeddings2D: embeddings2D,
            duplicateSuspects: duplicateSuspects,
            duplicateGroups: duplicateGroups,
            cachedCount: input.recordsByID.count
        )
    }

    func applyBagMLRecomputeOutput(
        _ output: BagMLRecomputeOutput,
        embeddingsKey: String,
        duplicatesKey: String
    ) {
        bagMLEvaluation = output.evaluation
        bagMLPredictions = output.predictions
        bagMLColorPredictions = output.colorPredictions
        bagMLBikeBrandPredictions = output.bikeBrandPredictions
        bagMLBikeBrandDetails = output.bikeBrandDetails
        bagMLSaddleFacingPredictions = output.saddleFacingPredictions
        bagMLSaddleFacingDetails = output.saddleFacingDetails
        bagMLOCRTokens = output.ocrTokens
        if let embeddings2D = output.embeddings2D {
            bagMLEmbeddings2D = embeddings2D
            lastEmbeddingRecordsKey = embeddingsKey
        }
        if let duplicateSuspects = output.duplicateSuspects {
            self.duplicateSuspects = duplicateSuspects
            lastDuplicatesKey = duplicatesKey
        }
        if let duplicateGroups = output.duplicateGroups {
            self.duplicateGroups = duplicateGroups
        }
        bagMLCachedCount = output.cachedCount
        bagMLVersion += 1
        Self.logger.info("Recomputed Bag ML (trained=\(self.bagMLEvaluation.labeledCount, privacy: .public), brands=\(self.bagMLEvaluation.distinctBrands, privacy: .public), cached=\(self.bagMLCachedCount, privacy: .public))")
        writeStatusSnapshot()
    }

    public func dismissDuplicateGroup(_ group: BagMLDuplicateGroup) {
        for pair in group.pairs {
            dismissedDuplicatePairKeys.insert(pair.id)
        }
        if group.memberIDs.count >= 2 {
            for i in 0..<(group.memberIDs.count - 1) {
                for j in (i + 1)..<group.memberIDs.count {
                    let parts = [group.memberIDs[i].uuidString, group.memberIDs[j].uuidString].sorted()
                    dismissedDuplicatePairKeys.insert("\(parts[0])|\(parts[1])")
                }
            }
        }
        let memberSet = Set(group.memberIDs)
        duplicateGroups.removeAll { $0.id == group.id }
        duplicateSuspects.removeAll { memberSet.contains($0.firstID) && memberSet.contains($0.secondID) }
        bagMLVersion += 1
        scheduleBagMLRecompute()
    }

    public func keepSpecimen(_ targetID: UUID, mergingGroup group: BagMLDuplicateGroup) {
        guard let target = fetchSpecimen(id: targetID) else {
            duplicateGroups.removeAll { $0.id == group.id }
            bagMLVersion += 1
            return
        }

        let sourceIDs = group.memberIDs.filter { $0 != targetID }
        for sourceID in sourceIDs {
            guard let source = fetchSpecimen(id: sourceID) else { continue }
            if isBlank(target.bikeBrand) { target.bikeBrand = source.bikeBrand }
            if isBlank(target.bagOrigin) { target.bagOrigin = source.bagOrigin }
            if isBlank(target.bagType) { target.bagType = source.bagType }
            if isBlank(target.bagColor) { target.bagColor = source.bagColor }
            if target.integrityRaw == nil { target.integrityRaw = source.integrityRaw }
            if target.bikeStateRaw == nil { target.bikeStateRaw = source.bikeStateRaw }
            if target.saddleFacingRaw == nil { target.saddleFacingRaw = source.saddleFacingRaw }
            if isBlank(target.notes) { target.notes = source.notes }
            if isBlank(target.neighborhoodOverride) && !isBlank(source.neighborhoodOverride) {
                target.neighborhoodOverride = source.neighborhoodOverride
                target.geoStatus = source.geoStatus
            }
            mergeSpecimen(source, into: target)
        }

        let mergedSet = Set(sourceIDs)
        duplicateGroups.removeAll { $0.id == group.id }
        duplicateSuspects.removeAll { mergedSet.contains($0.firstID) || mergedSet.contains($0.secondID) }
        bagMLVersion += 1
        if enableBagML {
            scheduleBagMLRecompute()
        }
    }

    public func makeWebPlateMLContext(specimens: [Specimen]) -> WebPlateMLContext {
        let cached = bagMLService.allCachedRecords()
        var trainingRecords: [(label: String, record: BagMLFeatureRecord)] = []
        for specimen in specimens {
            guard !autoAcceptedBagOriginIDs.contains(specimen.id),
                  let origin = specimen.bagOrigin?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !origin.isEmpty,
                  let record = cached[specimen.id] else {
                continue
            }
            trainingRecords.append((origin, record))
        }
        let embeddings2D = (bagMLEmbeddings2D.isEmpty && !cached.isEmpty)
            ? BagMLClassifier.projectEmbeddings2D(records: Array(cached.values))
            : bagMLEmbeddings2D
        return WebPlateMLContext(
            predictions: bagMLPredictions,
            records: cached,
            colorPredictions: bagMLColorPredictions,
            bikeBrandPredictions: bagMLBikeBrandPredictions,
            saddleFacingPredictions: bagMLSaddleFacingPredictions,
            embeddings2D: embeddings2D,
            autoAcceptedBagOriginIDs: autoAcceptedBagOriginIDs,
            evaluation: bagMLEvaluation,
            trainingRecords: trainingRecords,
            scannedCount: cached.count,
            reviewedTags: reviewedTags
        )
    }

    static func selectBestOpticalCapture(in specimen: Specimen, floorPx: Int) -> Capture? {
        let candidates = specimen.sortedCaptures.filter { !$0.missingFromPhotos }
        guard !candidates.isEmpty else { return specimen.sortedCaptures.first }
        return candidates.max { lhs, rhs in
            let lhsZoom = lhs.digitalZoomRatio ?? 1.0
            let rhsZoom = rhs.digitalZoomRatio ?? 1.0
            let lhsOptical = lhsZoom <= 1.05
            let rhsOptical = rhsZoom <= 1.05
            if lhsOptical != rhsOptical {
                return !lhsOptical && rhsOptical
            }
            let lhsEff = Double(max(lhs.orientedPixelWidth, lhs.orientedPixelHeight)) / max(lhsZoom, 1.0)
            let rhsEff = Double(max(rhs.orientedPixelWidth, rhs.orientedPixelHeight)) / max(rhsZoom, 1.0)
            if abs(lhsEff - rhsEff) > 50.0 {
                return lhsEff < rhsEff
            }
            return lhs.creationDate > rhs.creationDate
        }
    }

    public func ensureBagMLPrediction(for specimen: Specimen) async {
        guard enableBagML else { return }
        guard let hero = specimen.heroCapture, !hero.missingFromPhotos else { return }

        let framing = lockedFourByFiveFraming(for: specimen)
        let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: hero.localIdentifier, framing: framing)

        if bagMLService.cachedRecord(for: specimen.id, matchingFingerprint: fp) != nil {
            if bagMLPredictions[specimen.id] == nil {
                scheduleBagMLRecompute(immediate: true)
            }
            return
        }

        isPredictingSingleBagML = true
        defer { isPredictingSingleBagML = false }

        guard let image = await imageLoader.loadImage(
            localIdentifier: hero.localIdentifier,
            targetLongEdge: 1024,
            allowNetworkAccess: allowNetworkDownload
        ) else {
            return
        }

        do {
            let record = try await bagMLService.extractFeatures(
                from: image,
                framing: framing,
                specimenID: specimen.id,
                imageFingerprint: fp
            )
            bagMLService.store(record)
            try? bagMLService.saveCache()
            bagMLError = nil
            scheduleBagMLRecompute(immediate: true)
        } catch {
            bagMLError = error.localizedDescription
        }
    }

    /// Untagged, non-missing Specimens whose top guess passes the auto-accept threshold.
    public func bagMLAutoAcceptPlan() -> [BagMLAutoAcceptCandidate] {
        let untagged = Set(
            fetchAllSpecimens()
                .filter { !($0.heroCapture?.missingFromPhotos ?? true) && isBlank($0.bagOrigin) }
                .map(\.id)
        )
        return BagMLClassifier.autoAcceptPlan(
            predictions: bagMLPredictions,
            untaggedSpecimenIDs: untagged,
            threshold: bagMLAutoAcceptThreshold
        )
    }

    /// Sets Bag Origin on every Specimen in the plan in one step. Returns how many changed.
    @discardableResult
    public func autoAcceptBagMLOrigins() -> Int {
        let plan = bagMLAutoAcceptPlan()
        guard !plan.isEmpty else { return 0 }
        var batch: [UUID: String?] = [:]
        var accepted: Set<UUID> = []
        for candidate in plan {
            guard let specimen = fetchSpecimen(id: candidate.specimenID) else { continue }
            batch[specimen.id] = specimen.bagOrigin
            specimen.bagOrigin = candidate.label
            accepted.insert(specimen.id)
        }
        lastAutoAcceptBatch = batch
        autoAcceptedBagOriginIDs.formUnion(accepted)
        persistAndBackup()
        syncGeneration += 1
        scheduleBagMLRecompute()
        return accepted.count
    }

    /// Restores every Specimen of the last auto-accept to its previous Bag Origin.
    public func undoLastAutoAccept() {
        guard !lastAutoAcceptBatch.isEmpty else { return }
        for (id, previous) in lastAutoAcceptBatch {
            guard let specimen = fetchSpecimen(id: id) else { continue }
            specimen.bagOrigin = previous
            autoAcceptedBagOriginIDs.remove(id)
        }
        lastAutoAcceptBatch = [:]
        persistAndBackup()
        syncGeneration += 1
        scheduleBagMLRecompute()
    }

    public func scanAllForBagML(publishOnCompletion: Bool = true) {
        guard enableBagML, !isScanningBagML else { return }
        bagMLError = nil
        isScanningBagML = true
        bagMLProgressCompleted = 0

        let allSpecimens = fetchAllSpecimens()
        // Prioritize already-labeled specimens first, then newest unscanned captures at the top of the grid.
        let ordered = allSpecimens.sorted { lhs, rhs in
            let lhsLabeled = !(lhs.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let rhsLabeled = !(rhs.bagOrigin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if lhsLabeled != rhsLabeled {
                return lhsLabeled && !rhsLabeled
            }
            return lhs.capturedAt > rhs.capturedAt
        }

        struct ScanJob: Sendable {
            let specimenID: UUID
            let heroLocalIdentifier: String
            let framing: FramingState
            let fingerprint: String
        }

        var jobs: [ScanJob] = []
        jobs.reserveCapacity(ordered.count)
        for specimen in ordered {
            guard let hero = specimen.heroCapture, !hero.missingFromPhotos else { continue }
            let framing = lockedFourByFiveFraming(for: specimen)
            let fp = LiveSyncEngine.imageFingerprint(heroLocalIdentifier: hero.localIdentifier, framing: framing)
            let cached = bagMLService.cachedRecord(for: specimen.id, matchingFingerprint: fp)
            if cached == nil || cached?.subjectFrameCoverage == nil || (cached?.facingDescriptor.isEmpty ?? true) {
                jobs.append(ScanJob(
                    specimenID: specimen.id,
                    heroLocalIdentifier: hero.localIdentifier,
                    framing: framing,
                    fingerprint: fp
                ))
            }
        }

        bagMLProgressTotal = jobs.count
        if jobs.isEmpty {
            isScanningBagML = false
            scheduleBagMLRecompute(immediate: true)
            return
        }
        Self.logger.info("Starting Bag ML scan (jobs=\(jobs.count, privacy: .public))")
        writeStatusSnapshot()

        let serviceRef = bagMLService
        let loader = imageLoader
        let allowNet = allowNetworkDownload

        bagMLScanTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isScanningBagML = false
                self.bagMLScanTask = nil
            }

            let batchSize = 4
            var idx = 0
            var extractedCount = 0
            while idx < jobs.count {
                if Task.isCancelled { break }
                let end = min(idx + batchSize, jobs.count)
                let slice = Array(jobs[idx..<end])

                var loadedPairs: [(ScanJob, CGImage)] = []
                for job in slice {
                    if Task.isCancelled { break }
                    if let img = await loader.loadImage(
                        localIdentifier: job.heroLocalIdentifier,
                        targetLongEdge: 1024,
                        allowNetworkAccess: allowNet
                    ) {
                        loadedPairs.append((job, img))
                    }
                }

                await withTaskGroup(of: BagMLFeatureRecord?.self) { group in
                    for (job, img) in loadedPairs {
                        group.addTask {
                            try? await serviceRef.extractFeatures(
                                from: img,
                                framing: job.framing,
                                specimenID: job.specimenID,
                                imageFingerprint: job.fingerprint
                            )
                        }
                    }
                    for await record in group {
                        if let record {
                            serviceRef.store(record)
                            extractedCount += 1
                        }
                    }
                }

                idx = end
                self.bagMLProgressCompleted = idx
                if idx % 8 == 0 && idx < jobs.count {
                    Self.logger.info("Bag ML scan progress \(idx, privacy: .public)/\(jobs.count, privacy: .public)")
                    try? serviceRef.saveCache()
                    self.recomputeBagMLPredictions(includeHeavyGeometry: false)
                }
            }

            try? serviceRef.saveCache()
            self.isScanningBagML = false
            self.bagMLScanTask = nil
            self.scheduleBagMLRecompute(immediate: true)
            Self.logger.info("Bag ML scan completed (extracted=\(extractedCount, privacy: .public), jobs=\(jobs.count, privacy: .public))")
            if !Task.isCancelled && publishOnCompletion && extractedCount > 0 {
                self.scheduleLivePublish()
            }
        }
    }

    public func cancelBagMLScan() {
        bagMLScanTask?.cancel()
        bagMLScanTask = nil
        isScanningBagML = false
        try? bagMLService.saveCache()
        scheduleBagMLRecompute(immediate: true)
    }

    public func exportCreateMLDataset(to folderURL: URL) async throws -> Int {
        let specimens = fetchAllSpecimens()
        return try await bagMLService.exportCreateMLDataset(
            specimens: specimens,
            imageLoader: imageLoader,
            destinationFolder: folderURL,
            allowNetworkDownload: allowNetworkDownload
        ) { [weak self] completed, total in
            self?.bagMLProgressCompleted = completed
            self?.bagMLProgressTotal = total
        }
    }

    func lockedFourByFiveFraming(for specimen: Specimen) -> FramingState {
        let imgW = Double(max(specimen.heroCapture?.orientedPixelWidth ?? 1, 1))
        let imgH = Double(max(specimen.heroCapture?.orientedPixelHeight ?? 1, 1))
        let current = specimen.framing
        let lockedCrop = current.crop.enforcingAspectRatio(.fourByFive, imageWidth: imgW, imageHeight: imgH)
        return FramingState(
            crop: lockedCrop,
            rotationDegrees: current.rotationDegrees,
            aspectRatio: .fourByFive
        )
    }
}
