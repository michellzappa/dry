import DryAppUI
import SwiftUI

@main
struct DryApp: App {
    var body: some Scene {
        WindowGroup("Dry Photos Spike") {
            SpikeRootView()
        }
        .defaultSize(width: 1180, height: 760)
    }
}
