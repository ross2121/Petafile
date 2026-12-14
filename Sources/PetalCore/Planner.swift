import Foundation
import CryptoKit

public struct PlanItem: Identifiable {
    public var id = UUID()
    public var url: URL
    public var kind: FileKind
    public var paper: PaperType
    public var newName: String
    public var folderPath: String
    public var why: String
    public var isSelected = true
    public var duplicateOf: URL?
    public var skipReason: String?
    public var usedIntelligence = false
    public var ruleApplied = false
    public var documentDate: Date?

    public var oldName: String { url.lastPathComponent }
    public var renamed: Bool { newName != oldName }
}

public struct SortSettings: Codable, Equatable {
    public var naming = NamingStyle()
    public var yearFolders = true
    public var rules: [SortRule] = []
    public var learned: [LearnedRule] = []
    public var fiscalStartMonth = 1
    public init() {}

    enum CodingKeys: String, CodingKey { case naming, yearFolders, rules, learned, fiscalStartMonth }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        naming = try c.decodeIfPresent(NamingStyle.self, forKey: .naming) ?? NamingStyle()
        yearFolders = try c.decodeIfPresent(Bool.self, forKey: .yearFolders) ?? true
        rules = try c.decodeIfPresent([SortRule].self, forKey: .rules) ?? []
        learned = try c.decodeIfPresent([LearnedRule].self, forKey: .learned) ?? []
        fiscalStartMonth = try c.decodeIfPresent(Int.self, forKey: .fiscalStartMonth) ?? 1
    }
}

public enum Planner {
    static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "icloud"]
    static let projectMarkers: Set<String> = [".git", "package.json", "Cargo.toml", "Package.swift", "pom.xml", "go.mod", "pyproject.toml", "Makefile"]

    public static func folder(for kind: FileKind, paper: PaperType) -> String {
        switch kind {
        case .pdf, .document, .text, .image, .photo:
            if paper != .unknown { return paper.folder }
            return kind == .image ? "Images" : (kind == .photo ? "Photos" : "Documents")
        case .screenshot: return "Screenshots"
        case .video: return "Videos"
        case .audio: return "Audio"
        case .recording: return "Recordings"
        case .archive: return "Archives"
        case .installer, .disk: return "Installers"
        case .font: return "Fonts"
        case .design: return "Design"
        case .data: return "Data"
        case .spreadsheet: return "Spreadsheets"
        case .presentation: return "Presentations"
        case .ebook: return "Books"
        case .code: return "Code"
        case .app, .other: return ""
        }
    }

    public static func hash(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func candidates(in root: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey, .isPackageKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    public static func isProject(_ dir: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.contains { projectMarkers.contains($0) } || names.contains { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") }
    }

    public static func plan(root: URL, settings: SortSettings, progress: @escaping (Int, Int) -> Void = { _, _ in }) async -> [PlanItem] {
        await plan(urls: candidates(in: root), settings: settings, progress: progress)
    }

    public static func plan(urls: [URL], settings: SortSettings, progress: @escaping (Int, Int) -> Void = { _, _ in }) async -> [PlanItem] {
        var items: [PlanItem?] = Array(repeating: nil, count: urls.count)
        var seen: [String: URL] = [:]
        var hashes: [Int: String] = [:]
        for (index, url) in urls.enumerated() {
            if let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
               values.isDirectory == true || values.isPackage == true { continue }
            if let digest = hash(url) { hashes[index] = digest }
        }

        var done = 0
        let total = urls.count
        await withTaskGroup(of: (Int, PlanItem?).self) { group in
            var next = 0
            func launch() {
                guard next < urls.count else { return }
                let index = next
                next += 1
                let url = urls[index]
                group.addTask { (index, await analyze(url: url, settings: settings)) }
            }
            for _ in 0..<min(4, urls.count) { launch() }
            while let (index, item) = await group.next() {
                items[index] = item
                done += 1
                progress(done, total)
                launch()
            }
        }

        var originals: [String: Int] = [:]
        for (index, maybe) in items.enumerated() {
            guard let item = maybe, item.skipReason == nil, let digest = hashes[index] else { continue }
            if let current = originals[digest], let best = items[current] {
                if isBetterOriginal(item, than: best) { originals[digest] = index }
            } else {
                originals[digest] = index
            }
        }

        var result: [PlanItem] = []
        for (index, maybe) in items.enumerated() {
            guard var item = maybe else { continue }
            if item.skipReason == nil, let digest = hashes[index], let keep = originals[digest], keep != index, let original = items[keep] {
                item.duplicateOf = original.url
                item.folderPath = "Duplicates"
                item.newName = item.oldName
                item.why = "Identical to \(original.oldName), so it goes to Duplicates. Nothing is deleted."
            }
            if item.skipReason == nil, settings.yearFolders, item.duplicateOf == nil, !item.ruleApplied,
               [.invoice, .receipt, .bill, .bankStatement, .payslip].contains(item.paper),
               let year = item.documentDate.map({ String(Calendar.current.component(.year, from: $0)) }) ?? yearGuess(from: item.newName) {
                item.folderPath += "/\(year)"
            }
            result.append(item)
        }
        return result
    }

    static let copyMarker = try! NSRegularExpression(pattern: #"(\s\(\d+\)|\scopy(\s\d+)?|\s-\scopy)$"#, options: .caseInsensitive)

    static func looksLikeCopy(_ name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        return copyMarker.firstMatch(in: stem, range: NSRange(location: 0, length: (stem as NSString).length)) != nil
    }

    static func isBetterOriginal(_ candidate: PlanItem, than current: PlanItem) -> Bool {
        let c = looksLikeCopy(candidate.oldName), k = looksLikeCopy(current.oldName)
        if c != k { return !c }
        let cd = (try? candidate.url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantFuture
        let kd = (try? current.url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantFuture
        if cd != kd { return cd < kd }
        return candidate.oldName.count < current.oldName.count
    }

    static func yearGuess(from name: String) -> String? {
        let regex = try! NSRegularExpression(pattern: #"(20\d{2})-\d{2}-\d{2}"#)
        let ns = name as NSString
        guard let match = regex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    static func analyze(url: URL, settings: SortSettings) async -> PlanItem? {
        let fm = FileManager.default
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .creationDateKey, .contentModificationDateKey])
        let isDir = values?.isDirectory == true
        if isDir {
            let reason = isProject(url) ? "Code project, left alone." : (values?.isPackage == true ? "App or package, left alone." : "Folder, left alone.")
            return PlanItem(url: url, kind: .other, paper: .unknown, newName: url.lastPathComponent, folderPath: "", why: reason, isSelected: false, skipReason: reason)
        }
        let ext = url.pathExtension.lowercased()
        if partialExtensions.contains(ext) || url.lastPathComponent.hasPrefix(".") {
            let reason = ext == "icloud" ? "Still in iCloud, not downloaded." : "Still downloading or temporary."
            return PlanItem(url: url, kind: .other, paper: .unknown, newName: url.lastPathComponent, folderPath: "", why: reason, isSelected: false, skipReason: reason)
        }
        guard fm.isReadableFile(atPath: url.path) else {
            return PlanItem(url: url, kind: .other, paper: .unknown, newName: url.lastPathComponent, folderPath: "", why: "Not readable.", isSelected: false, skipReason: "Not readable.")
        }
        let kind = FileKind.detect(url)
        var date = values?.creationDate ?? values?.contentModificationDate ?? Date()
        if kind == .photo || kind == .image, let taken = PhotoDates.taken(url) { date = taken }
        let text = kind.isReadable ? await Reader.read(url, kind: kind) : ""
        let naming = await Namer.name(url: url, kind: kind, text: text, fileDate: date, style: settings.naming)
        let paper = naming.paper
        var target = folder(for: kind, paper: paper)
        var why = naming.why
        var ruleApplied = false
        var byYear = false
        if let rule = settings.rules.first(where: { $0.enabled && $0.matches(kind: kind, paper: paper, name: naming.name + " " + url.lastPathComponent, text: text) }) {
            target = rule.folder
            byYear = rule.byYear
            ruleApplied = true
            why += " Your rule: “\(rule.text)”."
        } else if let learnedFolder = Learner.folder(for: kind, paper: paper, learned: settings.learned) {
            target = learnedFolder
            ruleApplied = true
            why += " You moved a file like this to \(learnedFolder) before, so it goes there."
        }
        if paper == .taxDocument, !ruleApplied {
            let taxDate = naming.documentDate ?? Namer.dateInName(naming.name) ?? date
            target = "Tax/" + FiscalYear.label(for: taxDate, startMonth: settings.fiscalStartMonth)
            ruleApplied = true
        }
        if byYear {
            let year = (naming.documentDate ?? Namer.dateInName(naming.name)).map { String(Calendar.current.component(.year, from: $0)) } ?? yearGuess(from: naming.name) ?? String(Calendar.current.component(.year, from: date))
            target += "/\(year)"
        }
        return PlanItem(url: url, kind: kind, paper: paper, newName: naming.name, folderPath: target, why: why, usedIntelligence: naming.usedIntelligence, ruleApplied: ruleApplied, documentDate: naming.documentDate)
    }
}
