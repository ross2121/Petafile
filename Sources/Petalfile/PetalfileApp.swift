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
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--export-icon"), i + 1 < args.count {
            try? AppIconArt.writePNGs(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        applyIconStyle()
        if args.contains("--demo-notch") {
            let capture = ProcessInfo.processInfo.environment["PETAL_CAPTURE"] == "1"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                NotchPanel.shared.show(title: String(localized: "Petalfile sorted \(3) files"), detail: "ANA Boarding pass 2026-11-02.pdf\nWestern Power Distribution Bill $62.40", undoTitle: String(localized: "Undo"), onUndo: {}, hideFromCapture: !capture)
            }
        }
        if args.contains("--tour") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if args.contains("--record") {
                    AppModel.shared?.recordTour()
                } else {
                    AppModel.shared?.runTour()
                }
            }
        }
        NSApp.servicesProvider = provider
        NSUpdateDynamicServices()
    }
}

@main
struct PetalfileApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @AppStorage("textSize") private var textSize = 1

    var body: some Scene {
        WindowGroup("Petalfile") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
                .dynamicTypeSize(Prefs.textSizes[min(max(textSize, 0), Prefs.textSizes.count - 1)])
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandMenu("Go") {
                Button("Command Bar") { model.showCommandBar.toggle() }.keyboardShortcut("k", modifiers: .command)
            }
        }

        Settings { SettingsView() }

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
