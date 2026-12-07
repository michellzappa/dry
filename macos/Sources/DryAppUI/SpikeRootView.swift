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
                            Text(verbatim: signature.cameraModel)
                                .frame(width: 130, alignment: .leading)
                            Text(verbatim: signature.lensModel)
                                .frame(width: 260, alignment: .leading)
                                .lineLimit(1)
                            Text(verbatim: signature.focalLength35mm.map { "\($0)mm" } ?? "-")
                                .frame(width: 70, alignment: .trailing)
                            Text(verbatim: signature.digitalZoomRatio.map { String(format: "%.2fx", $0) } ?? "-")
                                .frame(width: 60, alignment: .trailing)
                            Text(verbatim: signature.classifiedProfile.displayLabel)
                                .frame(width: 170, alignment: .leading)
                            Text(verbatim: "\(signature.count)")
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
                Text(verbatim: "\(cluster.captures.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }

            HStack(spacing: 8) {
                ForEach(cluster.cameraProfiles, id: \.self) { profile in
                    Text(verbatim: profile.displayLabel)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }

                Spacer()

                Text(verbatim: geoBadgeText)
                    .font(.caption2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(geoBadgeColor)
            }
        }
        .padding(.vertical, 3)
    }

    private var geoBadgeText: String {
        if let geo = cluster.geo {
            return geo.displayLabel
        }
        return cluster.anchorLatitude != nil ? "GPS" : "No GPS"
    }

    private var geoBadgeColor: Color {
        switch cluster.geo?.status {
        case .resolved, .manualOverride:
            return .green
        case .outsideAmsterdam:
            return .secondary
        case .missingCoordinates:
            return .orange
        case nil:
            return cluster.anchorLatitude != nil ? .green : .orange
        }
    }
}

private struct ClusterDetailView: View {
    let cluster: SpikeClusterRecord

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Cluster Anchor") {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text("Anchor ID").foregroundStyle(.secondary)
                            Text(verbatim: cluster.id)
                                .textSelection(.enabled)
                        }
                        GridRow {
                            Text("Anchor Time").foregroundStyle(.secondary)
                            Text(cluster.anchorDate.formatted(date: .numeric, time: .standard))
                        }
                        GridRow {
                            Text("Time Span").foregroundStyle(.secondary)
                            Text(verbatim: "\(Int(cluster.timeSpanSeconds.rounded()))s")
                        }
                        GridRow {
                            Text("Anchor GPS").foregroundStyle(.secondary)
                            if let lat = cluster.anchorLatitude, let lon = cluster.anchorLongitude {
                                Text(verbatim: String(format: "%.6f, %.6f", lat, lon))
                            } else {
                                Text("Missing")
                            }
                        }
                        if let geo = cluster.geo {
                            GridRow {
                                Text("Neighborhood").foregroundStyle(.secondary)
                                Text(verbatim: geo.displayLabel)
                            }
                            if geo.status == .resolved {
                                GridRow {
                                    Text("Buurt / Wijk").foregroundStyle(.secondary)
                                    Text(verbatim: "\(geo.buurtName ?? "-") (\(geo.buurtCode ?? "-")) / \(geo.wijkName ?? "-") (\(geo.wijkCode ?? "-"))")
                                }
                                GridRow {
                                    Text("Stadsdeel").foregroundStyle(.secondary)
                                    Text(verbatim: "\(geo.stadsdeelName ?? "-") (\(geo.stadsdeelCode ?? "-"))")
                                }
                            }
                        }
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                GroupBox("Captures (\(cluster.captures.count))") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(cluster.captures.enumerated()), id: \.element.id) { index, capture in
                            if index > 0 {
                                Divider()
                            }
                            CaptureCard(capture: capture)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }
            .padding(16)
        }
    }
}

private struct CaptureCard: View {
    let capture: SpikeAssetRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: capture.originalFilename ?? capture.localIdentifier)
                    .font(.headline)
                Spacer()
                Text(verbatim: capture.exifStatus.rawValue.uppercased())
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
                        Text(verbatim: "\(capture.rawPixelWidth)x\(capture.rawPixelHeight) -> \(exif.orientedPixelWidth)x\(exif.orientedPixelHeight) (orient \(exif.exifOrientation))")
                    } else {
                        Text(verbatim: "\(capture.rawPixelWidth)x\(capture.rawPixelHeight)")
                    }
                }
                if let exif = capture.exif {
                    GridRow {
                        Text("Camera / Profile").foregroundStyle(.secondary)
                        Text(verbatim: "\(exif.cameraModel ?? "-") -> \(exif.profile.displayLabel)")
                    }
                    GridRow {
                        Text("Lens").foregroundStyle(.secondary)
                        Text(verbatim: exif.lensModel ?? "-")
                    }
                    GridRow {
                        Text("Focal / Zoom").foregroundStyle(.secondary)
                        Text(verbatim: "35mm: \(exif.focalLength35mm.map { "\($0)mm" } ?? "-"), zoom: \(exif.digitalZoomRatio.map { String(format: "%.2fx", $0) } ?? "-")")
                    }
                }
                GridRow {
                    Text("GPS").foregroundStyle(.secondary)
                    if let lat = capture.latitude, let lon = capture.longitude {
                        Text(verbatim: String(format: "%.6f, %.6f", lat, lon))
                    } else {
                        Text("Missing")
                    }
                }
                GridRow {
                    Text("Cloud ID").foregroundStyle(.secondary)
                    Text(verbatim: capture.cloudIdentifier ?? "-")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let error = capture.exifError {
                    GridRow {
                        Text("Error").foregroundStyle(.secondary)
                        Text(verbatim: error).foregroundStyle(.red)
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
