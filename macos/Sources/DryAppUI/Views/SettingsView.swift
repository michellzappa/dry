import DryCore
import SwiftUI

/// Settings sheet for watched album, clustering thresholds, resolution floor, and backup.
public struct SettingsView: View {
    @Bindable public var service: PhotoIngestionService
    @Environment(\.dismiss) private var dismiss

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
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 460)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }
}
