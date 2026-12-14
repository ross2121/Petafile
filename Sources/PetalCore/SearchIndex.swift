import Foundation
import NaturalLanguage
import FoundationModels

public struct IndexedDoc: Codable, Identifiable {
    public var id: String { path }
    public var path: String
    public var name: String
    public var kind: FileKind
    public var snippet: String
    public var modified: Date
    public var vector: Data?
    public var segments: [TranscriptSegment]? = nil
    public var paper: PaperType? = nil
    public var docDate: Date? = nil

    public var effectiveDate: Date { docDate ?? modified }
}

public struct SearchHit: Identifiable {
    public var id: String { doc.path }
    public var doc: IndexedDoc
    public var score: Double
    public var moment: TimeInterval? = nil
}

public struct ParsedQuery {
    public var terms: [String]
    public var kinds: Set<FileKind>
    public var range: ClosedRange<Date>?
    public var meaning: String
    public var rangeLabel: String?
}

public final class SearchIndex: ObservableObject {
    @Published public private(set) var docs: [String: IndexedDoc] = [:]
    @Published public private(set) var indexing = false
    let storeURL: URL
    static let embedding = NLEmbedding.sentenceEmbedding(for: .english)

    public init(storeURL: URL? = nil) {
        if let storeURL {
            self.storeURL = storeURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Petalfile", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.storeURL = base.appendingPathComponent("index.json")
        }
        if let data = try? Data(contentsOf: self.storeURL), let loaded = try? JSONDecoder().decode([IndexedDoc].self, from: data) {
            docs = Dictionary(uniqueKeysWithValues: loaded.map { ($0.path, $0) })
        }
    }

    func persist() {
        if let data = try? JSONEncoder().encode(Array(docs.values)) { try? data.write(to: storeURL, options: .atomic) }
    }

    static let embeddingLock = NSLock()

    static func vector(for text: String) -> Data? {
        embeddingLock.lock()
        defer { embeddingLock.unlock() }
        guard let embedding, let values = embedding.vector(for: String(text.prefix(600))) else { return nil }
        return values.map { Float($0) }.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func floats(_ data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0, na: Float = 0, nb: Float = 0
        for i in 0..<a.count { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
        let denom = (na.squareRoot() * nb.squareRoot())
        return denom == 0 ? 0 : Double(dot / denom)
    }

    @MainActor
    public func update(root: URL) async {
        indexing = true
        let existing = docs
        let urls = Self.files(in: root)
        let present = Set(urls.map(\.path))
        let resolvedRoot = root.resolvingSymlinksInPath().path
        let spellings = Set([root.path, resolvedRoot, "/private" + resolvedRoot, resolvedRoot.hasPrefix("/private") ? String(resolvedRoot.dropFirst(8)) : resolvedRoot])
        var next = existing.filter { entry in
            present.contains(entry.key) || !spellings.contains { entry.key.hasPrefix($0 + "/") }
        }
        let fresh = await withTaskGroup(of: IndexedDoc?.self) { group -> [IndexedDoc] in
            var queue = urls.makeIterator()
            var out: [IndexedDoc] = []
            func launch() {
                while let url = queue.next() {
                    let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                    if let old = existing[url.path], old.modified == modified { continue }
                    group.addTask { await Self.build(url: url, modified: modified) }
                    return
                }
            }
            for _ in 0..<4 { launch() }
            while let doc = await group.next() {
                if let doc { out.append(doc) }
                launch()
            }
            return out
        }
        for doc in fresh { next[doc.path] = doc }
        docs = next
        persist()
        indexing = false
    }

    static func files(in root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var urls: [URL] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true {
                if Planner.isProject(url) { enumerator.skipDescendants() }
                continue
            }
            if values?.isPackage == true { continue }
            urls.append(url)
        }
        return urls
    }

    static func build(url: URL, modified: Date) async -> IndexedDoc {
        let kind = FileKind.detect(url)
        var text = ""
        var segments: [TranscriptSegment]?
        if [.audio, .recording, .video].contains(kind) {
            if let transcript = await Transcriber.transcribe(url, kind: kind) {
                text = transcript.text
                segments = transcript.segments
            }
        } else if kind.isReadable {
            text = await Reader.read(url, kind: kind)
        }
        let snippet = String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(1200))
        let label = url.deletingPathExtension().lastPathComponent
        let detected = text.isEmpty ? PaperType.unknown : Extractor.extract(text).paper
        let paper: PaperType? = detected == .unknown ? nil : detected
        var docDate: Date?
        if kind == .photo || kind == .image { docDate = PhotoDates.taken(url) }
        else if !text.isEmpty { docDate = Extractor.extract(text).date }
        return IndexedDoc(path: url.path, name: url.lastPathComponent, kind: kind, snippet: snippet, modified: modified, vector: vector(for: label + ". " + snippet), segments: segments, paper: paper, docDate: docDate)
    }

    static let kindWords: [String: Set<FileKind>] = [
        "pdf": [.pdf], "pdfs": [.pdf], "screenshot": [.screenshot], "screenshots": [.screenshot],
        "photo": [.photo, .image], "photos": [.photo, .image], "picture": [.photo, .image, .screenshot], "pictures": [.photo, .image, .screenshot],
        "video": [.video], "videos": [.video], "recording": [.recording, .audio], "recordings": [.recording, .audio],
        "spreadsheet": [.spreadsheet], "spreadsheets": [.spreadsheet], "presentation": [.presentation], "presentations": [.presentation],
        "document": [.pdf, .document, .text], "documents": [.pdf, .document, .text], "installer": [.installer], "installers": [.installer],
    ]

    static let stop: Set<String> = ["the", "a", "an", "of", "to", "for", "my", "in", "on", "and", "or", "from", "with", "find", "show", "me", "all", "files", "file", "that", "i", "is", "was", "what"]

    public static func parse(_ query: String, now: Date = Date(), fiscalStartMonth: Int = 1) -> ParsedQuery {
        let query = query.replacingOccurrences(of: "’s", with: "").replacingOccurrences(of: "'s", with: "")
        var remaining = query
        var range: ClosedRange<Date>?
        var rangeLabel: String?
        if let fiscal = FiscalYear.parse(query, startMonth: fiscalStartMonth) {
            range = fiscal.range
            rangeLabel = fiscal.label
            remaining = remaining.replacingOccurrences(of: fiscal.matched, with: " ", options: .caseInsensitive)
        } else if let (found, matched) = relativeRange(in: query, now: now) {
            range = found
            rangeLabel = matched
            remaining = remaining.replacingOccurrences(of: matched, with: " ", options: .caseInsensitive)
        } else if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            let ns = query as NSString
            if let match = detector.matches(in: query, range: NSRange(location: 0, length: ns.length)).first, let date = match.date {
                let start = Calendar.current.startOfDay(for: date)
                range = start...start.addingTimeInterval(86_399)
                remaining = ns.replacingCharacters(in: match.range, with: " ")
            }
        }
        var kinds: Set<FileKind> = []
        var terms: [String] = []
        for raw in remaining.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let word = String(raw)
            if let k = kindWords[word] { kinds.formUnion(k); continue }
            if stop.contains(word) { continue }
            terms.append(word)
        }
        return ParsedQuery(terms: terms, kinds: kinds, range: range, meaning: terms.joined(separator: " "), rangeLabel: rangeLabel)
    }

    static func relativeRange(in query: String, now: Date) -> (ClosedRange<Date>, String)? {
        let cal = Calendar.current
        let lower = query.lowercased()
        func span(_ component: Calendar.Component, offset: Int) -> ClosedRange<Date>? {
            guard let anchor = cal.date(byAdding: component, value: offset, to: now),
                  let interval = cal.dateInterval(of: component, for: anchor) else { return nil }
            return interval.start...interval.end.addingTimeInterval(-1)
        }
        let phrases: [(String, () -> ClosedRange<Date>?)] = [
            ("yesterday", { span(.day, offset: -1) }),
            ("today", { span(.day, offset: 0) }),
            ("last week", { span(.weekOfYear, offset: -1) }),
            ("this week", { span(.weekOfYear, offset: 0) }),
            ("last month", { span(.month, offset: -1) }),
            ("this month", { span(.month, offset: 0) }),
            ("last year", { span(.year, offset: -1) }),
            ("this year", { span(.year, offset: 0) }),
        ]
        for (phrase, make) in phrases where lower.contains(phrase) {
            if let range = make() { return (range, phrase) }
        }
        if let regex = try? NSRegularExpression(pattern: #"(?:last|past)\s+(\d{1,3})\s+days?"#),
           let m = regex.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length)),
           let days = Int((lower as NSString).substring(with: m.range(at: 1))) {
            let start = cal.startOfDay(for: now).addingTimeInterval(-Double(days) * 86_400)
            return (start...now, (lower as NSString).substring(with: m.range))
        }
        for (index, month) in monthNames.enumerated() where lower.range(of: "\\b\(month)\\b", options: .regularExpression) != nil {
            if month == "may", lower.range(of: "\\b(in|from|of|during|since) may\\b|\\bmay (\\d|(19|20)\\d{2})", options: .regularExpression) == nil { continue }
            var comps = cal.dateComponents([.year], from: now)
            let matched = month
            if let yr = lower.range(of: "\\b(19|20)\\d{2}\\b", options: .regularExpression) {
                comps.year = Int(lower[yr])
                guard let range = monthRange(comps, index, cal) else { continue }
                return (range, matched)
            }
            comps.month = index + 1
            comps.day = 1
            guard var start = cal.date(from: comps) else { continue }
            if start > now, let prior = cal.date(byAdding: .year, value: -1, to: start) { start = prior }
            guard let end = cal.date(byAdding: .month, value: 1, to: start) else { continue }
            return (start...end.addingTimeInterval(-1), matched)
        }
        return nil
    }

    static func monthRange(_ base: DateComponents, _ index: Int, _ cal: Calendar) -> ClosedRange<Date>? {
        var comps = base
        comps.month = index + 1
        comps.day = 1
        guard let start = cal.date(from: comps), let end = cal.date(byAdding: .month, value: 1, to: start) else { return nil }
        return start...end.addingTimeInterval(-1)
    }

    static let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    static let wordEmbedding = NLEmbedding.wordEmbedding(for: .english)
    static var expansionCache: [String: [(word: String, weight: Double)]] = [:]

    static func expand(_ term: String) -> [(word: String, weight: Double)] {
        embeddingLock.lock()
        defer { embeddingLock.unlock() }
        if let cached = expansionCache[term] { return cached }
        var out: [(String, Double)] = [(term, 1)]
        if term.count >= 3, let wordEmbedding {
            for (word, distance) in wordEmbedding.neighbors(for: term, maximumCount: 8) where distance < 0.95 && word != term {
                out.append((word, 0.55))
            }
        }
        expansionCache[term] = out
        return out
    }

    static func tokens(_ text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
    }

    static func matches(_ word: String, in tokens: Set<String>) -> Bool {
        if tokens.contains(word) { return true }
        guard word.count >= 4 else { return false }
        return tokens.contains { token in token.count >= 4 && (token.hasPrefix(word) || word.hasPrefix(token)) }
    }

    static func strictMatch(_ term: String, doc: IndexedDoc, name: Set<String>, body: Set<String>) -> Bool {
        let key = RuleParser.normalize(term)
        if let row = RuleParser.table.first(where: { $0.names.contains(key) }) {
            if let paper = doc.paper, row.papers.contains(paper) { return true }
            if row.kinds.contains(doc.kind) { return true }
        }
        return matches(term, in: name) || matches(term, in: body)
    }

    public func search(_ query: String, limit: Int = 30, now: Date = Date(), strict: Bool = false, fiscalStartMonth: Int = 1) -> [SearchHit] {
        let parsed = Self.parse(query, now: now, fiscalStartMonth: fiscalStartMonth)
        if strict {
            var found: [SearchHit] = []
            for doc in docs.values {
                if !parsed.kinds.isEmpty && !parsed.kinds.contains(doc.kind) { continue }
                if let range = parsed.range, !range.contains(doc.effectiveDate) { continue }
                let name = Self.tokens(doc.name), body = Self.tokens(doc.snippet)
                guard parsed.terms.allSatisfy({ Self.strictMatch($0, doc: doc, name: name, body: body) }) else { continue }
                found.append(SearchHit(doc: doc, score: 1))
            }
            return Array(found.sorted { $0.doc.modified > $1.doc.modified }.prefix(limit))
        }
        let queryVector = Self.vector(for: parsed.meaning).map(Self.floats)
        let expanded = parsed.terms.map { Self.expand($0) }
        var hits: [SearchHit] = []
        for doc in docs.values {
            if !parsed.kinds.isEmpty && !parsed.kinds.contains(doc.kind) { continue }
            if let range = parsed.range, !range.contains(doc.effectiveDate) { continue }
            if parsed.terms.isEmpty {
                hits.append(SearchHit(doc: doc, score: 1))
                continue
            }
            let nameTokens = Self.tokens(doc.name)
            let bodyTokens = Self.tokens(doc.snippet)
            var keyword = 0.0
            for variants in expanded {
                var best = 0.0
                for (word, weight) in variants {
                    if Self.matches(word, in: nameTokens) { best = max(best, 3 * weight) }
                    else if Self.matches(word, in: bodyTokens) { best = max(best, 1.5 * weight) }
                }
                keyword += best
            }
            var semantic = 0.0
            if let queryVector, let vec = doc.vector.map(Self.floats) {
                semantic = max(0, Self.cosine(queryVector, vec))
            }
            if keyword > 0 || semantic >= 0.55 {
                var moment: TimeInterval?
                if let segments = doc.segments {
                    var bestScore = 0
                    for segment in segments {
                        let tokens = Self.tokens(segment.text)
                        let count = expanded.filter { variants in variants.contains { Self.matches($0.word, in: tokens) } }.count
                        if count > bestScore { bestScore = count; moment = segment.start }
                    }
                }
                hits.append(SearchHit(doc: doc, score: keyword + semantic * 2, moment: moment))
            }
        }
        return Array(hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.doc.modified > $1.doc.modified }.prefix(limit))
    }
}

@Generable
struct AskAnswer {
    @Guide(description: "A short direct answer using only the documents given. If the documents do not contain the answer, say you could not find it.")
    var answer: String
}

public struct AskResult {
    public var answer: String
    public var sources: [IndexedDoc]
    public var verified: Bool
}

public enum Ask {
    public static func figures(in text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"\d[\d,]*(?:\.\d+)?"#)
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    public static func verify(answer: String, against sources: [String]) -> Bool {
        let nums = figures(in: answer).map { $0.replacingOccurrences(of: ",", with: "") }.filter { $0.count >= 2 }
        if nums.isEmpty { return true }
        let haystack = sources.joined(separator: " ").replacingOccurrences(of: ",", with: "")
        return nums.allSatisfy { haystack.contains($0) }
    }

    public static func answer(_ question: String, index: SearchIndex) async -> AskResult? {
        let hits = index.search(question, limit: 4)
        guard !hits.isEmpty else { return AskResult(answer: "I could not find a file that covers that.", sources: [], verified: true) }
        guard Namer.intelligenceAvailable else {
            return AskResult(answer: "Apple Intelligence is off, so here are the closest files.", sources: hits.map(\.doc), verified: true)
        }
        let context = hits.enumerated().map { "Document \($0.offset + 1) (\($0.element.doc.name)):\n\($0.element.doc.snippet)" }.joined(separator: "\n\n")
        let session = LanguageModelSession(instructions: "Answer the question using only the documents. Be brief. Never guess a figure that is not printed in them.")
        do {
            let response = try await session.respond(to: "\(context)\n\nQuestion: \(question)", generating: AskAnswer.self)
            let text = response.content.answer
            let ok = verify(answer: text, against: hits.map(\.doc.snippet))
            return AskResult(answer: ok ? text : "I found related files but could not confirm the figures, so check them yourself.", sources: hits.map(\.doc), verified: ok)
        } catch {
            return AskResult(answer: "Could not ask the on-device model.", sources: hits.map(\.doc), verified: false)
        }
    }
}
