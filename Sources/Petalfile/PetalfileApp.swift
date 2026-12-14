import SwiftUI
import PetalCore

@main
struct PetalfileApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Petalfile") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowToolbarStyle(.unified)
    }
}
