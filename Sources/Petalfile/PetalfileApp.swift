import SwiftUI
import PetalCore

final class ServiceProvider: NSObject {
    private func urls(_ pboard: NSPasteboard) -> [URL] {
        (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    @objc func sortFiles(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let found = urls(pboard)
        Task { @MainActor in await AppModel.shared?.runService(urls: found, rename: false) }
    }

    @objc func renameFiles(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let found = urls(pboard)
        Task { @MainActor in await AppModel.shared?.runService(urls: found, rename: true) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let provider = ServiceProvider()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = provider
        AppModel.shared?.requestSystemAccess()
        NSUpdateDynamicServices()
    }
}

@main
struct PetalfileApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Petalfile") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandMenu("Go") {
                Button("Command Bar") { model.showCommandBar.toggle() }.keyboardShortcut("k", modifiers: .command)
            }
        }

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
