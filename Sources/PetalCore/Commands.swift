import Foundation

public struct CommandMove: Identifiable {
    public var id = UUID()
    public var from: URL
    public var to: URL
    public var kind: FileKind
    public var paper: PaperType?
    public var isSelected = true
}

public struct CommandPlan {
    public var text: String
    public var summary: String
    public var destination: String
    public var moves: [CommandMove]
}

public enum Commands {
    static let movePattern = try! NSRegularExpression(pattern: #"^(?:please\s+)?(?:move|put|file|send|shift)\s+(.+?)\s+(?:to|into|in|under)\s+(?:the\s+)?(.+?)(?:\s+folder)?$"#, options: .caseInsensitive)
    static let archivePattern = try! NSRegularExpression(pattern: #"^(?:please\s+)?(?:archive|clear out|tidy away|put away)\s+(.+)$"#, options: .caseInsensitive)

    public static func parse(_ text: String) -> (subject: String, destination: String)? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix(".") { trimmed.removeLast() }
        let ns = trimmed as NSString
        let full = NSRange(location: 0, length: ns.length)
        if let m = movePattern.firstMatch(in: trimmed, range: full) {
            return (ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)))
        }
        if let m = archivePattern.firstMatch(in: trimmed, range: full) {
            return (ns.substring(with: m.range(at: 1)), "\(Cleanup.archiveFolder)/Archived")
        }
        return nil
    }

    public static func looksLikeCommand(_ text: String) -> Bool { parse(text) != nil }

    public static func plan(_ text: String, index: SearchIndex, root: URL, now: Date = Date()) -> CommandPlan? {
        guard let (subject, destinationText) = parse(text) else { return nil }
        let parsed = SearchIndex.parse(subject, now: now)
        guard !(parsed.terms.isEmpty && parsed.kinds.isEmpty && parsed.range == nil) else { return nil }
        let components = destinationText.split(separator: "/").map { Namer.sanitize(String($0)) }.filter { !$0.isEmpty }
        guard !components.isEmpty else { return nil }
        let destination = components.joined(separator: "/")
        let target = components.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
        let rootPath = root.resolvingSymlinksInPath().path

        var moves: [CommandMove] = []
        for hit in index.search(subject, limit: 1000, now: now, strict: true) {
            let url = URL(fileURLWithPath: hit.doc.path)
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
            guard parent.hasPrefix(rootPath) else { continue }
            if parent == target.resolvingSymlinksInPath().path { continue }
            if hit.doc.path.contains("/\(Cleanup.archiveFolder)/") && !destination.hasPrefix(Cleanup.archiveFolder) { continue }
            moves.append(CommandMove(from: url, to: target.appendingPathComponent(url.lastPathComponent), kind: hit.doc.kind, paper: hit.doc.paper))
        }
        let summary = moves.isEmpty ? "Nothing matches “\(subject)”." : "Move \(moves.count) file\(moves.count == 1 ? "" : "s") matching “\(subject)” to \(destination)."
        return CommandPlan(text: text, summary: summary, destination: destination, moves: moves)
    }

    @discardableResult
    public static func apply(_ plan: CommandPlan, history: History) -> MoveOutcome {
        let fm = FileManager.default
        let batch = UUID()
        var moved = 0
        var failed: [(String, String)] = []
        for move in plan.moves where move.isSelected {
            let folder = move.to.deletingLastPathComponent()
            let target = Mover.uniqueURL(move.to)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try fm.moveItem(at: move.from, to: target)
                history.append(HistoryEntry(id: UUID(), batchID: batch, date: Date(), oldPath: move.from.path, newPath: target.path, reason: "Command: \(plan.text)", undone: false, kind: move.kind, paper: move.paper))
                moved += 1
            } catch {
                failed.append((move.from.lastPathComponent, error.localizedDescription))
            }
        }
        return MoveOutcome(moved: moved, failed: failed, batchID: batch)
    }
}
