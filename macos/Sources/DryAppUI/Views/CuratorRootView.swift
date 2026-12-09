import AppKit
import DryCore
import Photos
import SwiftData
import SwiftUI

/// Top-level window container hosting the single-screen Catalog workspace, Sync, Undo, Model, and Settings.
public struct CuratorRootView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Specimen.capturedAt, order: .forward)
    private var allSpecimens: [Specimen]

    @State private var service: PhotoIngestionService?
    @State private var requestedOriginFilter: String?
    @State private var showSettings: Bool = false
    @State private var showExportSheet: Bool = false
    @State private var showBagMLSheet: Bool = false

    public init() {}

    private var liveCount: Int {
        allSpecimens.filter { $0.status != .archived }.count
    }

    public var body: some View {
        Group {
            if let service {
                configuredBody(service: service)
            } else {
                ProgressView("Starting Dry...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if service == nil {
                let created = PhotoIngestionService(modelContext: modelContext)
                service = created
                await created.startUp()
            }
        }
    }

    @ViewBuilder
    private func configuredBody(service: PhotoIngestionService) -> some View {
        VStack(spacing: 0) {
            CatalogView(
                service: service,
                specimens: allSpecimens,
                requestedOriginFilter: $requestedOriginFilter
            )

            CuratorFooterBar(service: service)
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Text(verbatim: "Bikes: \(liveCount)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .fixedSize()

                CuratorLiveStatusMenu(
                    service: service,
                    showSettings: $showSettings
                )

                CuratorModelButton(
                    service: service,
                    showBagMLSheet: $showBagMLSheet
                )

                CuratorActionToolbarButtons(
                    service: service,
                    showSettings: $showSettings,
                    showExportSheet: $showExportSheet
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(service: service)
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(service: service, specimens: allSpecimens)
        }
        .sheet(isPresented: $showBagMLSheet) {
            BagMLSheet(
                service: service,
                specimens: allSpecimens,
                onFilterOrigin: { brandID in
                    requestedOriginFilter = brandID
                }
            )
        }
        .background {
            Button("") {
                Task {
                    await service.publishLiveNow(forceFullUpload: false)
                }
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)

            Button("") {
                Task {
                    await service.syncAlbum(retryPendingExif: true)
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        }
    }
}

private struct CuratorFooterBar: View {
    let service: PhotoIngestionService

    var body: some View {
        let authDenied = service.authorizationStatus == .denied || service.authorizationStatus == .restricted
        if authDenied || service.isSyncing || service.lastSyncSummary != nil || service.errorMessage != nil {
            Divider()
            HStack(spacing: 12) {
                if authDenied {
                    Text("Apple Photos access is turned off in System Settings.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if service.isSyncing {
                    ProgressView(
                        value: Double(service.progressCompleted),
                        total: Double(max(service.progressTotal, 1))
                    )
                    .frame(width: 120)
                    Text(verbatim: "Syncing \(service.progressCompleted)/\(service.progressTotal)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if let error = service.errorMessage {
                    Text(verbatim: error)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let summary = service.lastSyncSummary {
                    Text(verbatim: summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }
}

/// Opens the Model sheet. Shows scan progress while the on-device model scans new photos.
private struct CuratorModelButton: View {
    let service: PhotoIngestionService
    @Binding var showBagMLSheet: Bool

    var body: some View {
        Button {
            showBagMLSheet = true
        } label: {
            if service.isScanningBagML {
                Label {
                    Text(verbatim: "Model \(service.bagMLProgressCompleted)/\(max(service.bagMLProgressTotal, 1))")
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "cpu")
                }
            } else {
                Label("Model", systemImage: "cpu")
            }
        }
        .help("Open the Model sheet (⌘L)")
        .keyboardShortcut("l", modifiers: .command)
        .fixedSize()
    }
}

private struct CuratorActionToolbarButtons: View {
    let service: PhotoIngestionService
    @Binding var showSettings: Bool
    @Binding var showExportSheet: Bool

    var body: some View {
        Button {
            service.undo()
        } label: {
            Image(systemName: "arrow.uturn.backward")
        }
        .help("Undo (⌘Z)")
        .disabled(!service.canUndo)
        .keyboardShortcut("z", modifiers: .command)

        Button {
            service.redo()
        } label: {
            Image(systemName: "arrow.uturn.forward")
        }
        .help("Redo (⇧⌘Z)")
        .disabled(!service.canRedo)
        .keyboardShortcut("z", modifiers: [.command, .shift])

        Button {
            showSettings = true
        } label: {
            Image(systemName: "gearshape")
        }
        .help("Settings (⌘,)")
        .keyboardShortcut(",", modifiers: .command)

        Button {
            showExportSheet = true
        } label: {
            Label("Print Pack", systemImage: "printer")
        }
        .help("Export a Print Pack for the zine (⌘E)")
        .keyboardShortcut("e", modifiers: .command)
    }
}

private struct CuratorLiveStatusMenu: View {
    let service: PhotoIngestionService
    @Binding var showSettings: Bool

    var body: some View {
        let presentation = liveStatusPresentation(for: service)
        Menu {
            Text(verbatim: presentation.detail)
            Divider()
            Button("Sync Now (⌘⇧P)") {
                Task {
                    await service.publishLiveNow(forceFullUpload: false)
                }
            }
            .disabled(service.isLivePublishing)

            Button("Force Full Re-upload") {
                Task {
                    await service.publishLiveNow(forceFullUpload: true)
                }
            }
            .disabled(service.isLivePublishing)

            Button("Open Live Archive") {
                openLiveSite(service: service)
            }

            Divider()

            Button("Live Sync Settings...") {
                showSettings = true
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(presentation.color)
                    .frame(width: 7, height: 7)
                Text(verbatim: presentation.title)
                    .font(.caption.monospacedDigit())
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(presentation.detail)
    }

    private func liveStatusPresentation(
        for service: PhotoIngestionService
    ) -> (title: String, detail: String, color: Color) {
        switch service.livePublishStatus {
        case .disabled:
            return ("Live: Off", "Auto-publish is turned off in Settings.", .secondary)
        case .missingToken:
            return ("Live: Token", "Save a publish token in Settings to enable live sync.", .orange)
        case .syncing(let detail):
            return ("Publishing...", detail, .blue)
        case .idle(let syncedCount, let lastPublishedAt):
            let timeLabel = lastPublishedAt.map {
                $0.formatted(date: .omitted, time: .shortened)
            } ?? "not yet synced"
            return (
                "Live: \(syncedCount)",
                "Synced \(syncedCount) plates (\(timeLabel)).",
                .green
            )
        case .error(let message):
            return ("Live: Error", message, .red)
        }
    }

    private func openLiveSite(service: PhotoIngestionService) {
        let trimmed = service.livePublishEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed) {
            NSWorkspace.shared.open(url)
        }
    }
}
