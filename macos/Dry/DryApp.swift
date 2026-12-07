import DryAppUI
import SwiftData
import SwiftUI

@main
struct DryApp: App {
    private let container: ModelContainer

    init() {
        do {
            self.container = try DryModelContainer.makeContainer()
        } catch {
            fatalError("Failed to initialize Dry SwiftData container: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup("Dry") {
            CuratorRootView()
        }
        .modelContainer(container)
        .defaultSize(width: 1280, height: 820)

        Window("Phase 0 Photos Spike", id: "spike") {
            SpikeRootView()
        }
        .defaultSize(width: 1180, height: 760)
    }
}
