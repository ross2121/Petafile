import Foundation

public final class FolderWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private let url: URL
    private let delay: TimeInterval
    private let queue = DispatchQueue(label: "petalfile.watcher")
    private let onChange: () -> Void

    public init(url: URL, delay: TimeInterval = 2, onChange: @escaping () -> Void) {
        self.url = url
        self.delay = delay
        self.onChange = onChange
    }

    @discardableResult
    public func start() -> Bool {
        stop()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return false }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .link], queue: queue)
        source.setEventHandler { [weak self] in self?.schedule() }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        schedule()
        return true
    }

    func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public func stop() {
        pending?.cancel()
        source?.cancel()
        source = nil
    }

    deinit { stop() }
}

public final class AutoSorter {
    public let root: URL
    public let destination: URL
    public var settings: SortSettings
    public let history: History
    public var settleSeconds: TimeInterval = 3
    public var onSorted: (([HistoryEntry]) -> Void)?
    private var watcher: FolderWatcher?
    private var running = false
    private let lock = NSLock()

    public init(root: URL, destination: URL? = nil, settings: SortSettings, history: History, watchDelay: TimeInterval = 2) {
        self.root = root
        self.destination = destination ?? root
        self.settings = settings
        self.history = history
        self.watchDelay = watchDelay
    }

    private let watchDelay: TimeInterval

    private func beginRun() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if running { return false }
        running = true
        return true
    }

    private func endRun() {
        lock.lock()
        running = false
        lock.unlock()
    }

    @discardableResult
    public func start() -> Bool {
        let watcher = FolderWatcher(url: root, delay: watchDelay) { [weak self] in
            guard let self else { return }
            Task { _ = await self.runOnce() }
        }
        self.watcher = watcher
        return watcher.start()
    }

    public func stop() {
        watcher?.stop()
        watcher = nil
    }

    @discardableResult
    public func runOnce() async -> MoveOutcome? {
        guard beginRun() else { return nil }
        defer { endRun() }

        let plan = await Planner.plan(root: root, settings: settings)
        let cutoff = Date().addingTimeInterval(-settleSeconds)
        let ready = plan.filter { item in
            guard item.isSelected, item.skipReason == nil else { return false }
            guard item.renamed || !item.folderPath.isEmpty || destination != root else { return false }
            let modified = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return modified < cutoff
        }
        guard !ready.isEmpty else { return nil }
        let before = history.entries.count
        let outcome = Mover.apply(ready, root: destination, history: history)
        let added = Array(history.entries.dropFirst(before))
        if !added.isEmpty { onSorted?(added) }
        return outcome
    }
}

public enum WatchSources {
    public struct Source: Identifiable, Equatable {
        public var id: String { url.path }
        public var name: String
        public var url: URL
    }

    public static func suggested(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Source] {
        let candidates: [(String, String)] = [
            ("iCloud Drive Downloads", "Library/Mobile Documents/com~apple~CloudDocs/Downloads"),
            ("Mail attachments", "Library/Containers/com.apple.mail/Data/Library/Mail Downloads"),
        ]
        return candidates.compactMap { name, path in
            let url = home.appendingPathComponent(path, isDirectory: true)
            return FileManager.default.fileExists(atPath: url.path) ? Source(name: name, url: url) : nil
        }
    }
}
