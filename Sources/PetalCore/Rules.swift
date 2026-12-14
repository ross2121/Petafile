import Foundation

public struct RuleMatch: Codable, Equatable {
    public var papers: [PaperType] = []
    public var kinds: [FileKind] = []
    public var keywords: [String] = []
    public var senders: [String] = []
    public init() {}
}

public struct SortRule: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var text: String
    public var match: RuleMatch
    public var folder: String
    public var byYear: Bool
    public var enabled = true

    public func matches(kind: FileKind, paper: PaperType, name: String, text: String) -> Bool {
        if paper != .unknown, match.papers.contains(paper) { return true }
        if match.kinds.contains(kind) { return true }
        let lowerName = name.lowercased()
        let head = String(text.prefix(2000)).lowercased()
        if match.keywords.contains(where: { lowerName.contains($0) || head.contains($0) }) { return true }
        let top = String(text.prefix(400)).lowercased()
        if match.senders.contains(where: { lowerName.contains($0) || top.contains($0) }) { return true }
        return false
    }
}

public enum RuleParser {
    static let table: [(names: [String], papers: [PaperType], kinds: [FileKind])] = [
        (["bank statement", "statement"], [.bankStatement], []),
        (["invoice"], [.invoice], []),
        (["receipt"], [.receipt], []),
        (["bill", "utility bill"], [.bill], []),
        (["tax paper", "tax document", "tax form", "tax", "tax return"], [.taxDocument], []),
        (["ticket", "boarding pass", "flight"], [.ticket], []),
        (["booking", "reservation", "itinerary"], [.booking], []),
        (["contract", "agreement"], [.contract], []),
        (["payslip", "pay slip", "salary slip"], [.payslip], []),
        (["resume", "cv"], [.resume], []),
        (["medical record", "medical", "prescription", "lab report"], [.medical], []),
        (["insurance"], [.insurance], []),
        (["passport", "id", "identity document"], [.identity], []),
        (["manual", "user guide"], [.manual], []),
        (["screenshot"], [], [.screenshot]),
        (["photo", "picture", "image"], [], [.photo, .image]),
        (["video", "movie"], [], [.video]),
        (["recording", "voice memo", "voice note"], [], [.recording]),
        (["audio", "music", "song"], [], [.audio]),
        (["installer", "dmg"], [], [.installer]),
        (["archive", "zip"], [], [.archive]),
        (["pdf"], [], [.pdf]),
        (["spreadsheet", "excel"], [], [.spreadsheet]),
        (["presentation", "slide deck", "deck"], [], [.presentation]),
        (["font"], [], [.font]),
        (["ebook", "book"], [], [.ebook]),
        (["design file", "design"], [], [.design]),
    ]

    static let senderPrefixes = ["anything from ", "everything from ", "files from ", "mail from ", "stuff from ", "documents from ", "emails from ", "from "]

    static func singular(_ word: String) -> String {
        if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        if word.hasSuffix("sses") || word.hasSuffix("ches") || word.hasSuffix("shes") { return String(word.dropLast(2)) }
        if word.hasSuffix("s") && !word.hasSuffix("ss") { return String(word.dropLast()) }
        return word
    }

    static func normalize(_ phrase: String) -> String {
        var p = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        for lead in ["all my ", "all ", "any ", "every ", "my ", "the ", "your "] where p.hasPrefix(lead) { p = String(p.dropFirst(lead.count)) }
        let words = p.split(separator: " ").map(String.init)
        guard let last = words.last else { return p }
        return (words.dropLast() + [singular(last)]).joined(separator: " ")
    }

    public static func parse(_ input: String) -> SortRule? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix(".") || text.hasSuffix("!") { text.removeLast() }
        let pattern = #"^(.+?)\s+(?:should\s+)?(?:go|goes|move|moves|file|files|belong|belongs|put|get filed|are filed|is filed)\s+(?:in|into|to|under)\s+(?:the\s+)?(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let subject = ns.substring(with: m.range(at: 1))
        var folderPart = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)

        var byYear = false
        if let yr = try? NSRegularExpression(pattern: #",?\s*(?:sorted\s+|split\s+|organi[sz]ed\s+)?by\s+year\b"#, options: .caseInsensitive) {
            let f = folderPart as NSString
            if let r = yr.firstMatch(in: folderPart, range: NSRange(location: 0, length: f.length)) {
                byYear = true
                folderPart = f.replacingCharacters(in: r.range, with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        if folderPart.lowercased().hasSuffix(" folder") { folderPart = String(folderPart.dropLast(7)) }
        let components = folderPart.split(separator: "/").map { Namer.sanitize(String($0)) }.filter { !$0.isEmpty }
        guard !components.isEmpty else { return nil }
        let folder = components.joined(separator: "/")

        var match = RuleMatch()
        let parts = subject.replacingOccurrences(of: " and ", with: ",").replacingOccurrences(of: " or ", with: ",").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for part in parts {
            let lower = part.lowercased()
            if let prefix = senderPrefixes.first(where: { lower.hasPrefix($0) }) {
                let who = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !who.isEmpty { match.senders.append(who) }
                continue
            }
            let key = normalize(part)
            if let row = table.first(where: { $0.names.contains(key) }) {
                match.papers += row.papers
                match.kinds += row.kinds
            } else if !key.isEmpty {
                match.keywords.append(key)
            }
        }
        guard !(match.papers.isEmpty && match.kinds.isEmpty && match.keywords.isEmpty && match.senders.isEmpty) else { return nil }
        return SortRule(text: input.trimmingCharacters(in: .whitespacesAndNewlines), match: match, folder: folder, byYear: byYear)
    }
}

public struct LearnedRule: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var kind: FileKind
    public var paper: PaperType
    public var folder: String
    public var entryID: UUID
    public var example: String
}

public enum Learner {
    static func real(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

    public static func detect(history: History, root: URL, known: [LearnedRule]) -> [LearnedRule] {
        let handled = Set(known.map(\.entryID))
        let rootPath = real(root)
        let pending = history.entries.filter { entry in
            !entry.undone && entry.kind != nil && !handled.contains(entry.id)
                && real(URL(fileURLWithPath: entry.oldPath).deletingLastPathComponent()).hasPrefix(rootPath) && !FileManager.default.fileExists(atPath: entry.newPath)
        }
        guard !pending.isEmpty else { return [] }
        var byName: [String: [URL]] = [:]
        for url in SearchIndex.files(in: root) { byName[url.lastPathComponent, default: []].append(url) }
        var learned: [LearnedRule] = []
        for entry in pending.reversed() {
            let sortedURL = URL(fileURLWithPath: entry.newPath)
            guard let found = byName[sortedURL.lastPathComponent], found.count == 1 else { continue }
            let parent = real(found[0].deletingLastPathComponent())
            guard parent.hasPrefix(rootPath + "/") else { continue }
            let relative = String(parent.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            var comps = relative.split(separator: "/").map(String.init)
            if let last = comps.last, last.count == 4, last.allSatisfy(\.isNumber), comps.count > 1 { comps.removeLast() }
            guard let top = comps.first, top != Cleanup.archiveFolder, top != "Duplicates" else { continue }
            learned.append(LearnedRule(kind: entry.kind ?? .other, paper: entry.paper ?? .unknown, folder: comps.joined(separator: "/"), entryID: entry.id, example: sortedURL.lastPathComponent))
        }
        return learned
    }

    public static func folder(for kind: FileKind, paper: PaperType, learned: [LearnedRule]) -> String? {
        learned.last { $0.kind == kind && $0.paper == paper }?.folder
    }
}
