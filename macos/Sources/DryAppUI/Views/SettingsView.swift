import AppKit
import DryCore
import SwiftUI

/// Settings sheet for watched album, clustering thresholds, resolution floor, backup, and live web sync.
public struct SettingsView: View {
    @Bindable public var service: PhotoIngestionService
    @Environment(\.dismiss) private var dismiss

    @State private var publishTokenInput: String = ""
    @State private var hasPublishToken: Bool = false
    @State private var publishStatusMessage: String?
    @State private var isTestingLiveConnection: Bool = false

    public init(service: PhotoIngestionService) {
        self.service = service
    }

    public var body: some View {
        Form {
            Section("Apple Photos") {
                HStack {
                    TextField("Watched Album", text: $service.albumTitle)
                    if !service.availableAlbums.isEmpty {
                        Menu("Pick") {
                            ForEach(service.availableAlbums) { album in
                                Button("\(album.title) (\(album.assetCount))") {
                                    service.albumTitle = album.title
                                }
                            }
                        }
                    }
                }

                Toggle("Download headers and images from iCloud", isOn: $service.allowNetworkDownload)

                HStack {
                    Button("Sync & Retry Pending EXIF") {
                        Task {
                            await service.syncAlbum(retryPendingExif: true)
                        }
                    }
                    .disabled(service.isSyncing)

                    Button("Re-run Amsterdam Geo Lookup") {
                        service.refreshGeoForAllSpecimens()
                    }
                }
            }

            Section("Clustering Thresholds") {
                HStack {
                    Text("Max Time Delta (s)")
                    Spacer()
                    TextField("90", value: $service.maxTimeDelta, format: .number)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }

                HStack {
                    Text("Max Distance (m)")
                    Spacer()
                    TextField("15", value: $service.maxDistanceMeters, format: .number)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }

                HStack {
                    Text("Missing GPS Window (s)")
                    Spacer()
                    TextField("15", value: $service.missingGPSTimeDelta, format: .number)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }
            }

            Section("Print Resolution Floor") {
                HStack {
                    Text("Min Optical Long Edge (px)")
                    Spacer()
                    TextField("1600", value: $service.resolutionFloorPx, format: .number)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }
            }

            Section("Portable Curation Backup") {
                LabeledContent("Backup File") {
                    Text(verbatim: LibraryBackupService.defaultBackupURL().path)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }

                Button("Write Backup Now") {
                    service.saveAndBackup()
                }
            }

            Section("Live Web Archive") {
                Toggle("Auto-publish non-excluded bikes", isOn: $service.livePublishEnabled)

                TextField("Endpoint URL", text: $service.livePublishEndpoint)

                Picker("Public GPS Policy", selection: $service.livePublishGPSPolicy) {
                    ForEach(GPSPolicy.allCases, id: \.self) { policy in
                        Text(policy.displayLabel).tag(policy)
                    }
                }

                HStack {
                    SecureField(
                        hasPublishToken ? "Saved in Keychain (enter to replace)" : "Paste publish token",
                        text: $publishTokenInput
                    )
                    Button("Save Token") {
                        savePublishToken()
                    }
                    .disabled(publishTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if hasPublishToken {
                        Button("Clear Token") {
                            clearPublishToken()
                        }
                    }
                }

                if hasPublishToken {
                    Label("Publish token is saved in Keychain", systemImage: "checkmark.shield")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                HStack {
                    Button("Sync Now") {
                        Task {
                            await service.publishLiveNow(forceFullUpload: false)
                        }
                    }
                    .disabled(service.isLivePublishing || !hasPublishToken)

                    Button("Test Connection") {
                        Task {
                            isTestingLiveConnection = true
                            publishStatusMessage = await service.testLiveConnection()
                            isTestingLiveConnection = false
                        }
                    }
                    .disabled(isTestingLiveConnection || !hasPublishToken)

                    Button("Open Live Site") {
                        let trimmed = service.livePublishEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let url = URL(string: trimmed) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }

                if let publishStatusMessage {
                    Text(verbatim: publishStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let liveError = service.livePublishError {
                    Text(verbatim: liveError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 680)
        .onAppear {
            refreshTokenStatus()
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }

    private func refreshTokenStatus() {
        hasPublishToken = KeychainStore.loadPublishToken() != nil
        publishStatusMessage = nil
    }

    private func savePublishToken() {
        let trimmed = publishTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try KeychainStore.savePublishToken(trimmed)
            publishTokenInput = ""
            hasPublishToken = true
            publishStatusMessage = "Saved publish token in Keychain."
            service.refreshLivePublishStatus()
        } catch {
            publishStatusMessage = error.localizedDescription
        }
    }

    private func clearPublishToken() {
        do {
            try KeychainStore.deletePublishToken()
            hasPublishToken = false
            publishStatusMessage = "Removed publish token from Keychain."
            service.refreshLivePublishStatus()
        } catch {
            publishStatusMessage = error.localizedDescription
        }
    }
}
