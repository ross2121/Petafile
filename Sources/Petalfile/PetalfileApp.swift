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

        MenuBarExtra("Petalfile", systemImage: "leaf") {
            Toggle("Auto-sort \(model.root?.lastPathComponent ?? "")", isOn: $model.autoSort).disabled(model.root == nil)
            if !model.lastAutoSorted.isEmpty {
                Button("Undo last auto-sort") { model.undoLastAutoSort() }
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }
}
