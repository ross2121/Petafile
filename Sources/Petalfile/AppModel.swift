import SwiftUI
import AppKit
import PetalCore
import UserNotifications

enum Section: String, CaseIterable, Identifiable {
    case sort = "Sort"
    case search = "Search"
    case cleanup = "Clean Up"
    case history = "History"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .sort: return "leaf"
        case .search: return "magnifyingglass"
        case .cleanup: return "sparkles"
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
    @Published var autoSort: Bool {
        didSet { UserDefaults.standard.set(autoSort, forKey: "autoSort"); configureAutoSort() }
    }
    @Published var lastAutoSorted: [HistoryEntry] = []
    @Published var query = ""
    @Published var hits: [SearchHit] = []
    @Published var askAnswer: AskResult?
    @Published var asking = false
    @Published var cleanup: [CleanupItem] = []
    @Published var cleanupScanned = false
    let history = History()
    let index = SearchIndex()
    private var sorter: AutoSorter?

    init() {
        if let data = UserDefaults.standard.data(forKey: "settings"),
           let saved = try? JSONDecoder().decode(SortSettings.self, from: data) {
            settings = saved
        } else {
            settings = SortSettings()
        }
        autoSort = UserDefaults.standard.bool(forKey: "autoSort")
        if let path = UserDefaults.standard.string(forKey: "root") { root = URL(fileURLWithPath: path) }
        configureAutoSort()
    }

    func configureAutoSort() {
        sorter?.stop()
        sorter = nil
        guard autoSort, let root else { return }
        let sorter = AutoSorter(root: root, settings: settings, history: history)
        sorter.onSorted = { [weak self] entries in
            Task { @MainActor in self?.didAutoSort(entries) }
        }
        sorter.start()
        self.sorter = sorter
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func didAutoSort(_ entries: [HistoryEntry]) {
        lastAutoSorted = entries
        banner = "Auto-sorted \(entries.count) new file\(entries.count == 1 ? "" : "s")."
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = "Petalfile sorted \(entries.count) file\(entries.count == 1 ? "" : "s")"
        content.body = entries.prefix(3).map { URL(fileURLWithPath: $0.newPath).lastPathComponent }.joined(separator: "\n")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        Task { await scan() }
    }

    func undoLastAutoSort() {
        for entry in lastAutoSorted.reversed() { Mover.undo(entry, history: history) }
        lastAutoSorted = []
        banner = "Put the last auto-sorted files back."
        Task { await scan() }
    }

    func runSearch() {
        askAnswer = nil
        hits = query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : index.search(query)
    }

    func ask() {
        guard !query.isEmpty else { return }
        asking = true
        Task {
            askAnswer = await Ask.answer(query, index: index)
            asking = false
        }
    }

    func reindex() {
        guard let root else { return }
        Task { await index.update(root: root) }
    }

    func scanCleanup() {
        guard let root else { return }
        cleanup = Cleanup.scan(root: root)
        cleanupScanned = true
    }

    func archiveCleanup() {
        guard let root else { return }
        let outcome = Cleanup.archive(cleanup, root: root, history: history)
        banner = "Moved \(outcome.moved) files to “\(Cleanup.archiveFolder)”. Nothing was deleted."
        scanCleanup()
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
        configureAutoSort()
        Task { await scan() }
        reindex()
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
        reindex()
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
