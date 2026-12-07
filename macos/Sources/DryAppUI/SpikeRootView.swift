import DryCore
import Photos
import SwiftUI

/// Phase 0 diagnostic window for reading Apple Photos albums, EXIF headers, and clusters.
public struct SpikeRootView: View {
    @State private var service = PhotosSpikeService()
    @State private var selectedClusterId: String?
    @State private var showSignatures: Bool = true

    public init() {}

    public var body: some View {
        Group {
            if service.isAuthorized {
                authorizedBody
            } else {
                unauthorizedBody
            }
        }
        .task {
            service.refreshAuthorizationStatus()
        }
    }

    private var unauthorizedBody: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("Apple Photos Access Required")
                .font(.title2.weight(.semibold))

            Text(authorizationDescription)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            HStack(spacing: 12) {
                Button("Grant Apple Photos Access") {
                    Task {
                        await service.requestAccessAndLoadAlbums()
                    }
                }
                .buttonStyle(.borderedProminent)

                Button("Refresh Status") {
                    service.refreshAuthorizationStatus()
                }
            }

            if service.authorizationStatus == .denied || service.authorizationStatus == .restricted {
                Text("Enable Photos access in System Settings > Privacy & Security > Photos.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var authorizedBody: some View {
        VStack(spacing: 0) {
            controlBar
            Divider()
            summaryStrip
            Divider()

            if !service.signatures.isEmpty {
                signaturesPanel
                Divider()
            }

            NavigationSplitView {
                List(service.clusters, selection: $selectedClusterId) { cluster in
                    ClusterRow(cluster: cluster)
                        .tag(cluster.id)
                }
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
                .overlay {
                    if service.clusters.isEmpty && !service.isScanning {
                        ContentUnavailableView(
                            "No Scan Yet",
                            systemImage: "camera.aperture",
                            description: Text("Select an album and click Scan Album.")
                        )
                    }
                }
            } detail: {
                if let cluster = selectedCluster {
                    ClusterDetailView(cluster: cluster)
                } else {
                    ContentUnavailableView(
                        "Select a Cluster",
                        systemImage: "square.stack.3d.up",
                        description: Text("Pick a Specimen cluster on the left to inspect its Captures and EXIF tags.")
                    )
                }
            }

            if let status = service.statusMessage {
                Divider()
                HStack {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if let path = service.lastExportPath {
                        Text(path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
    }

    private var controlBar: some View {
        HStack(spacing: 12) {
            Picker("Album", selection: $service.selectedAlbumId) {
                ForEach(service.albums) { album in
                    Text("\(album.title) (\(album.assetCount))")
                        .tag(Optional(album.id))
                }
            }
            .frame(maxWidth: 280)

            Picker("Limit", selection: $service.scanLimit) {
                Text("Last 50").tag(50)
                Text("Last 200").tag(200)
                Text("All").tag(0)
            }
            .frame(width: 120)

            Toggle("iCloud", isOn: $service.allowNetworkDownload)
                .help("Download original headers from iCloud when not stored locally.")

            Button("Refresh Albums") {
                service.refreshAlbums()
            }
            .disabled(service.isScanning)

            Spacer()

            if service.isScanning {
                ProgressView(
                    value: Double(service.progressCompleted),
                    total: Double(max(service.progressTotal, 1))
                )
                .frame(width: 140)
                Text("\(service.progressCompleted)/\(service.progressTotal)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button("Scan Album") {
                Task {
                    await service.scanSelectedAlbum()
                    if selectedClusterId == nil || !service.clusters.contains(where: { $0.id == selectedClusterId }) {
                        selectedClusterId = service.clusters.first?.id
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(service.isScanning || service.selectedAlbumId == nil)

            Button("Retry Failed") {
                Task {
                    await service.retryFailedExif()
                }
            }
            .disabled(service.isScanning || !service.hasUnresolvedExif)

            Button("Save Spike JSON") {
                _ = service.exportReport()
            }
            .disabled(service.isScanning || service.assets.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var summaryStrip: some View {
        HStack(spacing: 20) {
            MetricLabel(title: "Assets", value: "\(service.assets.count)")
            MetricLabel(title: "Clusters", value: "\(service.clusters.count)")
            MetricLabel(title: "Extracted", value: "\(service.extractedCount)")
            MetricLabel(title: "Failed", value: "\(service.failedCount)")
            MetricLabel(title: "Pending", value: "\(service.pendingCount)")
            MetricLabel(title: "In iCloud", value: "\(service.inCloudCount)")
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var signaturesPanel: some View {
        DisclosureGroup("EXIF Camera Signatures (\(service.signatures.count))", isExpanded: $showSignatures) {
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 16) {
                        Text("Model").frame(width: 130, alignment: .leading)
                        Text("Lens").frame(width: 260, alignment: .leading)
                        Text("35mm eq").frame(width: 70, alignment: .trailing)
                        Text("Zoom").frame(width: 60, alignment: .trailing)
                        Text("Profile").frame(width: 170, alignment: .leading)
                        Text("Count").frame(width: 55, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                    ForEach(service.signatures) { signature in
                        HStack(spacing: 16) {
                            Text(signature.cameraModel)
                                .frame(width: 130, alignment: .leading)
                            Text(signature.lensModel)
                                .frame(width: 260, alignment: .leading)
                                .lineLimit(1)
                            Text(signature.focalLength35mm.map { "\($0)mm" } ?? "-")
                                .frame(width: 70, alignment: .trailing)
                            Text(signature.digitalZoomRatio.map { String(format: "%.2fx", $0) } ?? "-")
                                .frame(width: 60, alignment: .trailing)
                            Text(signature.classifiedProfile.displayLabel)
                                .frame(width: 170, alignment: .leading)
                            Text("\(signature.count)")
                                .frame(width: 55, alignment: .trailing)
                        }
                        .font(.caption.monospaced())
                    }
                }
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var selectedCluster: SpikeClusterRecord? {
        service.clusters.first { $0.id == selectedClusterId }
    }

    private var authorizationDescription: String {
        switch service.authorizationStatus {
        case .notDetermined:
            return "Grant read access so Dry can inspect albums, EXIF headers, and cluster geometry without copying photos."
        case .denied:
            return "Photos access is denied for Dry."
        case .restricted:
            return "Photos access is restricted by system policy."
        case .limited:
            return "Photos access is limited to selected items."
        case .authorized:
            return "Photos access is granted."
        @unknown default:
            return "Photos authorization status is unknown."
        }
    }
}

private struct MetricLabel: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 4) {
            Text(title + ":")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
        }
    }
}

private struct ClusterRow: View {
    let cluster: SpikeClusterRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(cluster.anchorDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                Spacer()
                Text("\(cluster.captures.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }

            HStack(spacing: 8) {
                ForEach(cluster.cameraProfiles, id: \.self) { profile in
                    Text(profile.displayLabel)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }

                Spacer()

                Text(cluster.anchorLatitude != nil ? "GPS" : "No GPS")
                    .font(.caption2)
                    .foregroundStyle(cluster.anchorLatitude != nil ? .green : .orange)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct ClusterDetailView: View {
    let cluster: SpikeClusterRecord

    var body: some View {
        List {
            Section("Cluster Anchor") {
                LabeledContent("Anchor ID", value: cluster.id)
                LabeledContent(
                    "Anchor Time",
                    value: cluster.anchorDate.formatted(date: .numeric, time: .standard)
                )
                LabeledContent("Time Span", value: "\(Int(cluster.timeSpanSeconds.rounded()))s")
                if let lat = cluster.anchorLatitude, let lon = cluster.anchorLongitude {
                    LabeledContent(
                        "Anchor GPS",
                        value: String(format: "%.6f, %.6f", lat, lon)
                    )
                } else {
                    LabeledContent("Anchor GPS", value: "Missing")
                }
            }

            Section("Captures (\(cluster.captures.count))") {
                ForEach(cluster.captures) { capture in
                    CaptureCard(capture: capture)
                }
            }
        }
    }
}

private struct CaptureCard: View {
    let capture: SpikeAssetRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(capture.originalFilename ?? capture.localIdentifier)
                    .font(.headline)
                Spacer()
                Text(capture.exifStatus.rawValue.uppercased())
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(statusColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(statusColor)
            }

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    Text("Captured").foregroundStyle(.secondary)
                    Text(capture.creationDate.formatted(date: .numeric, time: .standard))
                }
                GridRow {
                    Text("Raw -> Oriented").foregroundStyle(.secondary)
                    if let exif = capture.exif {
                        Text("\(capture.rawPixelWidth)x\(capture.rawPixelHeight) -> \(exif.orientedPixelWidth)x\(exif.orientedPixelHeight) (orient \(exif.exifOrientation))")
                    } else {
                        Text("\(capture.rawPixelWidth)x\(capture.rawPixelHeight)")
                    }
                }
                if let exif = capture.exif {
                    GridRow {
                        Text("Camera / Profile").foregroundStyle(.secondary)
                        Text("\(exif.cameraModel ?? "-") -> \(exif.profile.displayLabel)")
                    }
                    GridRow {
                        Text("Lens").foregroundStyle(.secondary)
                        Text(exif.lensModel ?? "-")
                    }
                    GridRow {
                        Text("Focal / Zoom").foregroundStyle(.secondary)
                        Text("35mm: \(exif.focalLength35mm.map { "\($0)mm" } ?? "-"), zoom: \(exif.digitalZoomRatio.map { String(format: "%.2fx", $0) } ?? "-")")
                    }
                }
                GridRow {
                    Text("GPS").foregroundStyle(.secondary)
                    if let lat = capture.latitude, let lon = capture.longitude {
                        Text(String(format: "%.6f, %.6f", lat, lon))
                    } else {
                        Text("Missing")
                    }
                }
                GridRow {
                    Text("Cloud ID").foregroundStyle(.secondary)
                    Text(capture.cloudIdentifier ?? "-")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let error = capture.exifError {
                    GridRow {
                        Text("Error").foregroundStyle(.secondary)
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .font(.caption.monospaced())
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        switch capture.exifStatus {
        case .extracted: return .green
        case .pending: return .orange
        case .failed: return .red
        }
    }
}
