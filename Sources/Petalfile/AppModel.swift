import SwiftUI
import AppKit
import PetalCore

enum Section: String, CaseIterable, Identifiable {
    case sort = "Sort"
    case history = "History"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .sort: return "leaf"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var section: Section = .sort
    @Published var root: URL?
    @Published var items: [PlanItem] = []
    @Published var scanning = false
    @Published var progress: (done: Int, total: Int) = (0, 0)
    @Published var settings: SortSettings {
        didSet { saveSettings() }
    }
    @Published var banner: String?
    let history = History()

    init() {
        if let data = UserDefaults.standard.data(forKey: "settings"),
           let saved = try? JSONDecoder().decode(SortSettings.self, from: data) {
            settings = saved
        } else {
            settings = SortSettings()
        }
        if let path = UserDefaults.standard.string(forKey: "root") { root = URL(fileURLWithPath: path) }
    }

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: "settings") }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = url
        UserDefaults.standard.set(url.path, forKey: "root")
        Task { await scan() }
    }

    func scan() async {
        guard let root else { return }
        scanning = true
        banner = nil
        progress = (0, 0)
        let result = await Planner.plan(root: root, settings: settings) { done, total in
            Task { @MainActor in self.progress = (done, total) }
        }
        items = result
        scanning = false
    }

    var movable: [PlanItem] { items.filter { $0.isSelected && $0.skipReason == nil } }

    func sort() {
        guard let root else { return }
        let outcome = Mover.apply(items, root: root, history: history)
        banner = outcome.failed.isEmpty
            ? "Sorted \(outcome.moved) files. Undo any time from History."
            : "Sorted \(outcome.moved) files, \(outcome.failed.count) could not be moved."
        Task { await scan() }
    }

    func undo(batch: UUID) {
        let count = Mover.undoBatch(batch, history: history)
        banner = "Put back \(count) files under their old names."
        Task { await scan() }
    }

    func undo(entry: HistoryEntry) {
        if Mover.undo(entry, history: history) {
            banner = "Put back \(URL(fileURLWithPath: entry.oldPath).lastPathComponent)."
            Task { await scan() }
        }
    }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
