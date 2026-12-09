import AppKit
import DryCore
import SwiftUI

/// Settings sheet: the watched album and the live site publish token.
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

                Button("Sync Album (⇧⌘R)") {
                    Task {
                        await service.syncAlbum(retryPendingExif: true)
                    }
                }
                .disabled(service.isSyncing)
            }

            Section("Live Site") {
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

                HStack {
                    Button("Publish Now (⇧⌘P)") {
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
                        if let url = URL(string: service.livePublishEndpoint) {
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
        .frame(width: 520, height: 320)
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
