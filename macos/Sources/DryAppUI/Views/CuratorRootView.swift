import AppKit
import DryCore
import SwiftData
import SwiftUI

/// Primary workspace mode in Dry.
public enum WorkspaceMode: String, CaseIterable, Sendable {
    case triage
    case catalog

    public var displayLabel: String {
        switch self {
        case .triage: return "Triage"
        case .catalog: return "Catalog"
        }
    }
}

/// Top-level window container hosting Triage, Catalog, Sync, Undo, and Settings.
public struct CuratorRootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow

    @Query(sort: \Specimen.capturedAt, order: .forward)
    private var allSpecimens: [Specimen]

    @State private var service: PhotoIngestionService?
    @State private var workspaceMode: WorkspaceMode = .catalog
    @State private var selectedSpecimenID: UUID?
    @State private var triageScopedIDs: [UUID]?
    @State private var triageScopeLabel: String?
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
                if created.isAuthorized {
                    await created.syncAlbum(retryPendingExif: false)
                    if !created.isScanningBagML {
                        created.scanAllForBagML(publishOnCompletion: true)
                    }
                }
                created.scheduleLivePublish()
            }
        }
    }

    @ViewBuilder
    private func configuredBody(service: PhotoIngestionService) -> some View {
        Group {
            if service.isAuthorized {
                VStack(spacing: 0) {
                    switch workspaceMode {
                    case .triage:
                        TriageView(
                            service: service,
                            specimens: allSpecimens,
                            selectedSpecimenID: $selectedSpecimenID,
                            scopedSpecimenIDs: triageScopedIDs,
                            scopeLabel: triageScopeLabel,
                            onClearScope: {
                                triageScopedIDs = nil
                                triageScopeLabel = nil
                            },
                            onOpenBagML: {
                                showBagMLSheet = true
                            }
                        )
                    case .catalog:
                        CatalogView(
                            service: service,
                            specimens: allSpecimens,
                            onOpenInTriage: { specimen, scopedIDs, scopeLabel in
                                selectedSpecimenID = specimen.id
                                triageScopedIDs = scopedIDs
                                triageScopeLabel = scopeLabel
                                workspaceMode = .triage
                            }
                        )
                    }

                    if service.isSyncing || service.lastSyncSummary != nil || service.errorMessage != nil {
                        Divider()
                        footerStatusBar(service: service)
                    }
                }
            } else {
                unauthorizedPrompt(service: service)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker(selection: $workspaceMode) {
                    ForEach(WorkspaceMode.allCases, id: \.self) { mode in
                        Text(mode.displayLabel).tag(mode)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            ToolbarItemGroup(placement: .automatic) {
                Text(verbatim: "Bikes: \(liveCount)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .fixedSize()

                liveStatusMenu(service: service)

                if service.isScanningBagML {
                    Button {
                        showBagMLSheet = true
                    } label: {
                        Text(verbatim: "ML \(service.bagMLProgressCompleted)/\(max(service.bagMLProgressTotal, 1))")
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help("Scanning photos with Apple Vision on-device")
                }

                Button {
                    showBagMLSheet = true
                } label: {
                    Label("Bag ML", systemImage: "cpu")
                }
                .help("Train & Scan Bag Brands On-Device (⌘L)")
                .keyboardShortcut("l", modifiers: .command)
                .fixedSize()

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
                    service.saveAndBackup()
                } label: {
                    Image(systemName: "externaldrive.badge.checkmark")
                }
                .help("Save & Backup (⌘S)")
                .keyboardShortcut("s", modifiers: .command)

                Button {
                    Task {
                        await service.syncAlbum(retryPendingExif: true)
                    }
                } label: {
                    Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(service.isSyncing)
                .keyboardShortcut("r", modifiers: [.command, .shift])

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
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export Web Bundle or Print Pack (⌘E)")
                .keyboardShortcut("e", modifiers: .command)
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
                onOpenInTriage: { specimen in
                    selectedSpecimenID = specimen.id
                    triageScopedIDs = nil
                    triageScopeLabel = nil
                    workspaceMode = .triage
                }
            )
        }
        .background {
            Group {
                Button("") { workspaceMode = .triage }
                    .keyboardShortcut("1", modifiers: .command)
                Button("") { workspaceMode = .catalog }
                    .keyboardShortcut("2", modifiers: .command)
                Button("") {
                    Task {
                        await service.publishLiveNow(forceFullUpload: false)
                    }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        }
    }

    private func unauthorizedPrompt(service: PhotoIngestionService) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("Apple Photos Access Required")
                .font(.title2.weight(.semibold))

            Text("Grant read access so Dry can watch your \(service.albumTitle) album without duplicating photos.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 12) {
                Button("Grant Apple Photos Access") {
                    Task {
                        await service.requestAccessAndSync()
                    }
                }
                .buttonStyle(.borderedProminent)

                Button("Open Phase 0 Spike") {
                    openWindow(id: "spike")
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func footerStatusBar(service: PhotoIngestionService) -> some View {
        HStack(spacing: 12) {
            if service.isSyncing {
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

            if let backupPath = service.lastBackupPath {
                Text(verbatim: "Backup: \(backupPath)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func liveStatusMenu(service: PhotoIngestionService) -> some View {
        let presentation = liveStatusPresentation(for: service)
        return Menu {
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
