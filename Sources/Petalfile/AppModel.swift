import SwiftUI
import AppKit
import PetalCore
import UserNotifications

enum Section: String, CaseIterable, Identifiable {
    case sort = "Sort"
    case browse = "Browse"
    case search = "Search"
    case cleanup = "Clean Up"
    case collections = "Collections"
    case rules = "Rules"
    case history = "History"

    var id: String { rawValue }
    var localizedName: String { String(localized: String.LocalizationValue(rawValue)) }

    var icon: String {
        switch self {
        case .sort: return "leaf"
        case .browse: return "folder"
        case .search: return "magnifyingglass"
        case .cleanup: return "sparkles"
        case .collections: return "rectangle.stack"
        case .rules: return "text.badge.checkmark"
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
    @Published var photoGroups: [PhotoGroup] = []
    @Published var photosScanned = false
    @Published var cards: [URL] = []
    @Published var extraSources: [WatchSources.Source] = WatchSources.suggested()
    @Published var enabledSources: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabledSources), forKey: "sources"); configureAutoSort() }
    }
    private var extraSorters: [AutoSorter] = []
    @Published var trips: [DocCollection] = []
    @Published var studies: [DocCollection] = []
    @Published var memories: [DocCollection] = []
    @Published var lastBundle: URL?
    @Published var lastCommandBatch: UUID?
    @Published var showCommandBar = false
    @Published var barPrefill: String?
    @Published var pendingCommand: CommandPlan?
    @Published var summaryTarget: URL?
    @Published var ruleDraft = ""
    @Published var ruleError: String?
    let history = History()
    static var shared: AppModel?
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
        enabledSources = Set(UserDefaults.standard.stringArray(forKey: "sources") ?? [])
        Occasions.provider = Prefs.occasionsOn ? SystemOccasions() : nil
        cards = CameraImport.cards()
        if let path = UserDefaults.standard.string(forKey: "root") { root = URL(fileURLWithPath: path) }
        configureAutoSort()
        AppModel.shared = self
    }

    var draftRule: SortRule? { RuleParser.parse(ruleDraft) }

    func addRule() {
        guard let rule = RuleParser.parse(ruleDraft) else {
            ruleError = String(localized: "Try: “Bank statements go in Finance, by year.”")
            return
        }
        settings.rules.append(rule)
        ruleDraft = ""
        ruleError = nil
        configureAutoSort()
        Task { await scan() }
    }

    func removeRule(_ id: UUID) {
        settings.rules.removeAll { $0.id == id }
        configureAutoSort()
        Task { await scan() }
    }

    func forget(_ id: UUID) {
        settings.learned.removeAll { $0.id == id }
        Task { await scan() }
    }

    func learnFromMoves() {
        guard let root else { return }
        let found = Learner.detect(history: history, root: root, known: settings.learned)
        if !found.isEmpty { settings.learned += found }
    }

    func runService(urls: [URL], rename: Bool) async {
        guard !urls.isEmpty else { return }
        var serviceSettings = settings
        if rename { serviceSettings.naming.onlyUnclear = false }
        var moved = 0
        for url in urls {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let folderMode = isDir.boolValue && !Planner.isProject(url) && url.pathExtension != "app"
            let base = folderMode ? url : url.deletingLastPathComponent()
            var plan = folderMode
                ? await Planner.plan(root: url, settings: serviceSettings)
                : await Planner.plan(urls: [url], settings: serviceSettings)
            if rename {
                for index in plan.indices {
                    plan[index].folderPath = ""
                    plan[index].duplicateOf = nil
                }
            }
            moved += Mover.apply(plan, root: base, history: history).moved
        }
        banner = rename ? String(localized: "Renamed \(moved) files.") : String(localized: "Sorted \(moved) files.")
        announce(title: rename ? String(localized: "Petalfile renamed \(moved) files") : String(localized: "Petalfile sorted \(moved) files"), body: String(localized: "Undo from History."), undo: nil)
        await scan()
    }

    func notify(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func configureAutoSort() {
        sorter?.stop()
        sorter = nil
        extraSorters.forEach { $0.stop() }
        extraSorters = []
        guard autoSort, let root else { return }
        for source in extraSources where enabledSources.contains(source.id) {
            let extra = AutoSorter(root: source.url, destination: root, settings: settings, history: history)
            extra.onSorted = { [weak self] entries in Task { @MainActor in self?.didAutoSort(entries) } }
            extra.start()
            extraSorters.append(extra)
        }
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
        banner = String(localized: "Auto-sorted \(entries.count) new files.")
        let names = entries.prefix(3).map { URL(fileURLWithPath: $0.newPath).lastPathComponent }.joined(separator: "\n")
        announce(title: String(localized: "Petalfile sorted \(entries.count) files"), body: names, undo: { [weak self] in self?.undoLastAutoSort() })
        Task { await scan() }
    }

    func announce(title: String, body: String, undo: (() -> Void)?) {
        notify(title: title, body: body)
        let quiet = Prefs.quiet.isQuiet(focused: FocusMonitor.isFocused)
        guard !quiet else { return }
        if Prefs.notchOn {
            NotchPanel.shared.show(title: title, detail: body, undoTitle: String(localized: "Undo"), onUndo: undo, hideFromCapture: Prefs.privateNotch)
        }
        if Prefs.soundsOn { SoundPlayer.shared.play() }
    }

    func undoLastAutoSort() {
        for entry in lastAutoSorted.reversed() { Mover.undo(entry, history: history) }
        lastAutoSorted = []
        banner = String(localized: "Put the last auto-sorted files back.")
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
        Task {
            await index.update(root: root)
            await refreshCollections()
        }
    }

    func refreshCollections() async {
        let docs = Array(index.docs.values)
        trips = Collections.trips(from: docs)
        studies = Collections.studies(from: docs)
        let base = Collections.memories(from: docs)
        let titles = await Collections.memoryTitles(for: base)
        memories = Collections.memories(from: docs, titles: titles)
    }

    func gather(_ collection: DocCollection) {
        guard let root else { return }
        pendingCommand = Collections.plan(collection, root: root)
    }

    func bundleReceipts(label: String, range: ClosedRange<Date>?, includeInvoices: Bool) {
        guard let root else { return }
        if let result = Bundles.receipts(index: index, root: root, range: range, label: label, includeInvoices: includeInvoices) {
            lastBundle = result.url
            banner = includeInvoices
                ? String(localized: "Zipped \(result.count) receipts and invoices into \(result.url.lastPathComponent). Your originals are untouched.")
                : String(localized: "Zipped \(result.count) receipts into \(result.url.lastPathComponent). Your originals are untouched.")
        } else {
            banner = includeInvoices
                ? String(localized: "No receipts or invoices found for \(label).")
                : String(localized: "No receipts found for \(label).")
        }
    }

    func scanCleanup() {
        guard let root else { return }
        cleanup = Cleanup.scan(root: root)
        cleanupScanned = true
        photosScanned = false
        photoGroups = []
        Task.detached { [root] in
            let groups = BestShots.scan(root: root)
            await MainActor.run { self.photoGroups = groups; self.photosScanned = true }
        }
    }

    func archiveNearDuplicates() {
        guard let root else { return }
        let outcome = BestShots.archiveOthers(photoGroups, root: root, history: history)
        banner = String(localized: "Kept the best of each group and moved \(outcome.moved) near-duplicates to “\(Cleanup.archiveFolder)”.")
        scanCleanup()
    }

    func importFromCamera(_ card: URL) {
        guard let root else { return }
        Task.detached {
            let result = CameraImport.importMedia(from: card, to: root)
            await MainActor.run {
                self.banner = String(localized: "Imported \(result.copied) from \(card.lastPathComponent), \(result.skipped) already there.")
                self.notify(title: String(localized: "Camera import done"), body: String(localized: "\(result.copied) new files copied."))
            }
        }
    }

    func snapshotWindows(tag: String) {
        let dir = URL(fileURLWithPath: "/tmp/petal-snap", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (i, window) in NSApp.windows.enumerated() where window.isVisible && window.frame.width > 200 {
            guard let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(tag)-\(i).png"))
        }
    }

    func snapshotSettings() {
        let host = NSHostingView(rootView: SettingsView())
        host.frame = NSRect(x: 0, y: 0, width: 500, height: 640)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let dir = URL(fileURLWithPath: "/tmp/petal-snap", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("settings.png"))
    }

    func recordTour(fps: Int = 6, secondsPerStep: Int = 6) {
        let dir = URL(fileURLWithPath: "/tmp/petal-snap/frames", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let steps = tourSteps
        let perStep = fps * secondsPerStep
        var frame = 0
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Recording the tour")
        let writer = DispatchQueue(label: "petal.record")
        func capture() {
            let step = frame / perStep
            if frame % perStep == 0 {
                guard step < steps.count else {
                    writer.async {
                        DispatchQueue.main.async {
                            ProcessInfo.processInfo.endActivity(activity)
                            NSApp.terminate(nil)
                        }
                    }
                    return
                }
                steps[step]()
            }
            if frame % perStep == perStep * 3 / 4 {
                snapshotWindows(tag: "step\(step)")
            }
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "Petalfile" && $0.frame.width > 400 }),
               let view = window.contentView?.superview ?? window.contentView,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                let url = dir.appendingPathComponent(String(format: "%05d.png", frame))
                frame += 1
                writer.async { try? rep.representation(using: .png, properties: [:])?.write(to: url) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1 / Double(fps)) { capture() }
        }
        capture()
    }

    var tourSteps: [() -> Void] {
        [
            { self.section = .sort; Task { await self.scan() } },
            { self.sort() },
            { self.section = .browse },
            { self.section = .search; self.query = "flight to Tokyo"; self.runSearch() },
            { self.section = .cleanup; self.scanCleanup() },
            { self.section = .collections },
            { self.section = .rules; self.ruleDraft = "Bank statements go in Finance, by year." },
            { self.section = .history },
            { self.section = .sort; self.barPrefill = "move last month's receipts to Taxes"; self.showCommandBar = true },
            { self.showCommandBar = false; self.snapshotSettings() },
        ]
    }

    func runTour() {
        for (i, step) in tourSteps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 6) { step() }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 6 + 4.5) { self.snapshotWindows(tag: "step\(i)") }
        }
    }

    func prepare(command text: String) {
        if let root, Bundles.parseRequest(text) != nil {
            showCommandBar = false
            if let result = Bundles.run(text, index: index, root: root, fiscalStartMonth: settings.fiscalStartMonth) {
                lastBundle = result.url
                banner = String(localized: "Zipped \(result.count) files into \(result.url.lastPathComponent). Your originals are untouched.")
            } else {
                banner = String(localized: "I could not find receipts or invoices for that. Try “bundle this month's receipts”.")
            }
            return
        }
        guard let root, let plan = Commands.plan(text, index: index, root: root) else {
            banner = String(localized: "I could not work out which files you mean.")
            return
        }
        showCommandBar = false
        pendingCommand = plan
    }

    func confirmCommand() {
        guard let plan = pendingCommand else { return }
        let outcome = Commands.apply(plan, history: history)
        pendingCommand = nil
        lastCommandBatch = outcome.batchID
        banner = String(localized: "Moved \(outcome.moved) files to \(plan.destination).")
        Task { await scan() }
    }

    func undoLastCommand() {
        guard let batch = lastCommandBatch else { return }
        undo(batch: batch)
        lastCommandBatch = nil
    }

    func requestSystemAccess() {
        Task { await SystemOccasions.requestAccess() }
    }

    func archiveCleanup() {
        guard let root else { return }
        let outcome = Cleanup.archive(cleanup, root: root, history: history)
        banner = String(localized: "Moved \(outcome.moved) files to “\(Cleanup.archiveFolder)”. Nothing was deleted.")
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
        learnFromMoves()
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
            ? String(localized: "Sorted \(outcome.moved) files. Undo any time from History.")
            : String(localized: "Sorted \(outcome.moved) files, \(outcome.failed.count) could not be moved.")
        Task { await scan() }
    }

    func undo(batch: UUID) {
        let count = Mover.undoBatch(batch, history: history)
        banner = String(localized: "Put back \(count) files under their old names.")
        Task { await scan() }
    }

    func undo(entry: HistoryEntry) {
        if Mover.undo(entry, history: history) {
            banner = String(localized: "Put back \(URL(fileURLWithPath: entry.oldPath).lastPathComponent).")
            Task { await scan() }
        }
    }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
