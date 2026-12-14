import Foundation

public struct MoveOutcome {
    public var moved: Int
    public var failed: [(name: String, error: String)]
    public var batchID: UUID
}

public enum Mover {
    public static func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var counter = 2
        while true {
            let name = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            counter += 1
        }
    }

    @discardableResult
    public static func apply(_ items: [PlanItem], root: URL, history: History) -> MoveOutcome {
        let fm = FileManager.default
        let batch = UUID()
        var moved = 0
        var failed: [(String, String)] = []
        for item in items where item.isSelected && item.skipReason == nil {
            let folder = item.folderPath.isEmpty ? root : root.appendingPathComponent(item.folderPath, isDirectory: true)
            let desired = folder.appendingPathComponent(Namer.sanitize(item.newName))
            if desired.standardizedFileURL == item.url.standardizedFileURL { continue }
            let target = uniqueURL(desired)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try fm.moveItem(at: item.url, to: target)
                history.append(HistoryEntry(id: UUID(), batchID: batch, date: Date(), oldPath: item.url.path, newPath: target.path, reason: item.why, undone: false, kind: item.kind, paper: item.paper))
                moved += 1
            } catch {
                failed.append((item.url.lastPathComponent, error.localizedDescription))
            }
        }
        return MoveOutcome(moved: moved, failed: failed, batchID: batch)
    }

    @discardableResult
    public static func undo(_ entry: HistoryEntry, history: History) -> Bool {
        let fm = FileManager.default
        guard !entry.undone, fm.fileExists(atPath: entry.newPath) else { return false }
        let original = URL(fileURLWithPath: entry.oldPath)
        let target = uniqueURL(original)
        do {
            try fm.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(atPath: entry.newPath, toPath: target.path)
            history.markUndone(entry.id)
            let folder = URL(fileURLWithPath: entry.newPath).deletingLastPathComponent()
            if (try? fm.contentsOfDirectory(atPath: folder.path).filter { $0 != ".DS_Store" })?.isEmpty == true {
                try? fm.removeItem(at: folder)
            }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    public static func undoBatch(_ batchID: UUID, history: History) -> Int {
        let entries = history.entries.filter { $0.batchID == batchID && !$0.undone }.reversed()
        return entries.reduce(0) { $0 + (undo($1, history: history) ? 1 : 0) }
    }
}
