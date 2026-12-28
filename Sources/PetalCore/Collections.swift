import Foundation
import NaturalLanguage

public enum CollectionKind: String {
    case trip = "Trips"
    case study = "Studies"
    case memory = "Memories"
}

public struct DocCollection: Identifiable {
    public var id = UUID()
    public var title: String
    public var kind: CollectionKind
    public var docs: [IndexedDoc]
    public var start: Date?
    public var end: Date?
}

public enum Collections {
    static func places(in text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var out: [String] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            if tag == .placeName {
                let name = String(text[range]).lowercased()
                if !out.contains(name) { out.append(name) }
            }
            return true
        }
        return out
    }

    public static func trips(from docs: [IndexedDoc]) -> [DocCollection] {
        let anchors = docs.filter { [.ticket, .booking].contains($0.paper) }
        guard !anchors.isEmpty else { return [] }
        let usable = anchors.map { places(in: $0.snippet) }

        var parent = Array(anchors.indices)
        func find(_ i: Int) -> Int { parent[i] == i ? i : { parent[i] = find(parent[i]); return parent[i] }() }
        let window: TimeInterval = 21 * 86_400
        for i in anchors.indices {
            for j in anchors.indices where j > i {
                guard !Set(usable[i]).isDisjoint(with: usable[j]),
                      abs(anchors[i].effectiveDate.timeIntervalSince(anchors[j].effectiveDate)) <= window else { continue }
                parent[find(i)] = find(j)
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in anchors.indices where !usable[i].isEmpty { groups[find(i), default: []].append(i) }

        let anchorPaths = Set(anchors.map(\.path))
        var result: [DocCollection] = []
        for members in groups.values {
            var counts: [String: Int] = [:]
            for i in members { for place in usable[i] { counts[place, default: 0] += 1 } }
            let best = counts.max { lhs, rhs in lhs.value != rhs.value ? lhs.value < rhs.value : (usable[members[0]].firstIndex(of: lhs.key) ?? 0) < (usable[members[0]].firstIndex(of: rhs.key) ?? 0) }!.key
            let anchorDocs = members.map { anchors[$0] }
            let dates = anchorDocs.map(\.effectiveDate)
            let stays = anchorDocs.filter { $0.paper == .booking }.compactMap { Extractor.latestDate(in: $0.snippet) }
            let start = dates.min()!
            let end = (dates + stays.filter { $0 >= start && $0 <= start.addingTimeInterval(60 * 86_400) }).max()!
            let span = end.timeIntervalSince(start)
            var attached: [IndexedDoc] = []
            for doc in docs where !anchorPaths.contains(doc.path) {
                let mentions = doc.snippet.lowercased().contains(best) || doc.name.lowercased().contains(best)
                var inWindow = false
                if [.photo, .image, .video].contains(doc.kind), span <= 30 * 86_400 {
                    inWindow = doc.effectiveDate >= start.addingTimeInterval(-86_400) && doc.effectiveDate <= end.addingTimeInterval(3 * 86_400)
                }
                if mentions || inWindow { attached.append(doc) }
            }
            let all = anchorDocs + attached
            guard all.count >= 2 else { continue }
            result.append(DocCollection(title: "\(best.capitalized) trip", kind: .trip, docs: all, start: start, end: end))
        }
        return result.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }

    static let stop: Set<String> = ["there", "their", "these", "those", "which", "would", "could", "should", "about", "other", "where", "while", "being", "after", "before", "because", "between", "through", "under", "using", "first", "second", "third", "again", "every", "since", "still", "though", "within", "without", "another", "important", "following", "example", "however", "general", "different", "number", "numbers", "using", "section", "chapter", "figure", "table", "notes"]

    static func topTerms(_ text: String, count: Int = 6) -> [String] {
        var freq: [String: Int] = [:]
        for raw in text.lowercased().split(whereSeparator: { !$0.isLetter }) where raw.count >= 6 && !stop.contains(String(raw)) {
            freq[String(raw), default: 0] += 1
        }
        return freq.filter { $0.value >= 2 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(count).map(\.key)
    }

    public static func studies(from docs: [IndexedDoc]) -> [DocCollection] {
        let eligible = docs.filter {
            [.pdf, .document, .text, .presentation, .ebook].contains($0.kind) && $0.snippet.count >= 200
                && ($0.paper == nil || [.notes, .manual, .letter].contains($0.paper!))
        }
        let terms = eligible.map { Set(topTerms($0.snippet)) }
        var parent = Array(eligible.indices)
        func find(_ i: Int) -> Int { parent[i] == i ? i : { parent[i] = find(parent[i]); return parent[i] }() }
        for i in eligible.indices {
            for j in eligible.indices where j > i && terms[i].intersection(terms[j]).count >= 2 { parent[find(i)] = find(j) }
        }
        var groups: [Int: [Int]] = [:]
        for i in eligible.indices { groups[find(i), default: []].append(i) }
        var result: [DocCollection] = []
        for members in groups.values where members.count >= 3 {
            var df: [String: Int] = [:]
            for i in members { for t in terms[i] { df[t, default: 0] += 1 } }
            guard let topic = df.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key else { continue }
            let docs = members.map { eligible[$0] }
            result.append(DocCollection(title: topic.capitalized, kind: .study, docs: docs, start: docs.map(\.effectiveDate).min(), end: docs.map(\.effectiveDate).max()))
        }
        return result.sorted { $0.docs.count > $1.docs.count }
    }

    public static func memories(from docs: [IndexedDoc], minPhotos: Int = 3, titles: [Date: String] = [:]) -> [DocCollection] {
        let cal = Calendar.current
        let photos = docs.filter { [.photo, .image].contains($0.kind) && !$0.path.contains("/\(Cleanup.archiveFolder)/") }
        let byDay = Dictionary(grouping: photos) { cal.startOfDay(for: $0.effectiveDate) }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE d MMMM"
        return byDay.filter { $0.value.count >= minPhotos }.map { day, list in
            let title = titles[day] ?? formatter.string(from: day)
            return DocCollection(title: title, kind: .memory, docs: list.sorted { $0.effectiveDate < $1.effectiveDate }, start: day, end: day)
        }.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }

    public static func memoryTitles(for collections: [DocCollection]) async -> [Date: String] {
        var out: [Date: String] = [:]
        for c in collections { if let day = c.start, let t = await Occasions.title(for: day) { out[day] = t } }
        return out
    }

    public static func plan(_ collection: DocCollection, root: URL) -> CommandPlan {
        let name = Namer.sanitize(collection.title)
        var folder = "\(collection.kind.rawValue)/\(name)"
        if collection.kind == .memory, let day = collection.start {
            let year = Calendar.current.component(.year, from: day)
            folder = "Memories/\(year)/\(Namer.dateString(day)) \(name)"
        }
        let target = folder.split(separator: "/").reduce(root) { $0.appendingPathComponent(String($1), isDirectory: true) }
        let rootPath = root.resolvingSymlinksInPath().path
        var moves: [CommandMove] = []
        for doc in collection.docs {
            let url = URL(fileURLWithPath: doc.path)
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
            guard parent.hasPrefix(rootPath), parent != target.resolvingSymlinksInPath().path else { continue }
            moves.append(CommandMove(from: url, to: target.appendingPathComponent(url.lastPathComponent), kind: doc.kind, paper: doc.paper))
        }
        return CommandPlan(text: "Gather \(collection.title)", summary: "Gather \(moves.count) files for “\(collection.title)” into \(folder).", destination: folder, moves: moves)
    }
}

public enum Bundles {
    public static let folder = "Bundles"

    public static func receipts(index: SearchIndex, root: URL, range: ClosedRange<Date>?, label: String, includeInvoices: Bool = false) -> (url: URL, count: Int)? {
        let wanted: Set<PaperType> = includeInvoices ? [.receipt, .invoice] : [.receipt]
        let docs = index.docs.values.filter { doc in
            guard let paper = doc.paper, wanted.contains(paper) else { return false }
            if doc.path.contains("/\(Cleanup.archiveFolder)/") || doc.path.contains("/\(folder)/") { return false }
            if let range, !range.contains(doc.effectiveDate) { return false }
            return true
        }
        guard !docs.isEmpty else { return nil }
        let fm = FileManager.default
        let name = Namer.sanitize("\(includeInvoices ? "Receipts and invoices" : "Receipts") \(label)")
        let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true).appendingPathComponent(name, isDirectory: true)
        defer { try? fm.removeItem(at: staging.deletingLastPathComponent()) }
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for doc in docs.sorted(by: { $0.effectiveDate < $1.effectiveDate }) {
                try fm.copyItem(at: URL(fileURLWithPath: doc.path), to: Mover.uniqueURL(staging.appendingPathComponent(URL(fileURLWithPath: doc.path).lastPathComponent)))
            }
            let outDir = root.appendingPathComponent(folder, isDirectory: true)
            try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
            let zip = Mover.uniqueURL(outDir.appendingPathComponent("\(name).zip"))
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--keepParent", "--norsrc", "--noextattr", "--noqtn", staging.path, zip.path]
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { return nil }
            return (zip, docs.count)
        } catch {
            return nil
        }
    }

    public static func parseRequest(_ text: String) -> String? {
        let regex = try! NSRegularExpression(pattern: #"^(?:please\s+)?(?:bundle|zip up|zip|package|collect)\s+(.+)$"#, options: .caseInsensitive)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) else { return nil }
        return (trimmed as NSString).substring(with: m.range(at: 1))
    }

    public static func run(_ text: String, index: SearchIndex, root: URL, fiscalStartMonth: Int = 1, now: Date = Date()) -> (url: URL, count: Int)? {
        guard let subject = parseRequest(text) else { return nil }
        let parsed = SearchIndex.parse(subject, now: now, fiscalStartMonth: fiscalStartMonth)
        let keys = parsed.terms.map(RuleParser.normalize)
        guard keys.contains("receipt") || keys.contains("invoice") else { return nil }
        let label = parsed.rangeLabel.map { $0.capitalized.replacingOccurrences(of: "Fy ", with: "FY ") } ?? "All"
        return receipts(index: index, root: root, range: parsed.range, label: label, includeInvoices: keys.contains("invoice"))
    }
}
