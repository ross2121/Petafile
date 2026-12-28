import Foundation
import FoundationModels

@Generable
struct PaperFacts {
    @Guide(description: "The organisation, shop or person the document is from, as printed. Empty if unknown.")
    var sender: String
    @Guide(description: "A short title for what this is, two to five words, no dates or amounts. Name the specific subject, such as a place, person, company or topic, whenever the text mentions one.")
    var title: String
}

public struct NamingStyle: Codable, Equatable {
    public var dateAtStart: Bool
    public var onlyUnclear: Bool

    public init(dateAtStart: Bool = false, onlyUnclear: Bool = true) {
        self.dateAtStart = dateAtStart
        self.onlyUnclear = onlyUnclear
    }
}

public struct Naming {
    public var name: String
    public var why: String
    public var paper: PaperType
    public var usedIntelligence: Bool
    public var documentDate: Date? = nil
}

public enum Namer {
    public static var intelligenceAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static let unclearPatterns: [NSRegularExpression] = [
        "^img[_-]?\\d+", "^dsc[_-]?\\d+", "^pxl_", "^screenshot", "^screen shot", "^download", "^untitled", "^document", "^scan",
        "^new recording", "^\\d+$", "^[0-9a-f\\-]{16,}$", "^copy of", "^file", "^invoice$", "^receipt$", "^image", "^photo", "\\(\\d+\\)$",
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    public static func isUnclear(_ stem: String) -> Bool {
        let range = NSRange(location: 0, length: (stem as NSString).length)
        return unclearPatterns.contains { $0.firstMatch(in: stem, range: range) != nil }
    }

    public static func sanitize(_ name: String) -> String {
        var cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        cleaned = cleaned.replacingOccurrences(of: #"(?<=\p{L}),(?=\p{L})"#, with: ", ", options: .regularExpression)
        cleaned = String(cleaned.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        cleaned = cleaned.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        return String(cleaned.prefix(120))
    }

    static func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    public static func name(url: URL, kind: FileKind, text: String, fileDate: Date, style: NamingStyle) async -> Naming {
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        let facts = Extractor.extract(text)
        let hasText = text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20

        if style.onlyUnclear && !isUnclear(stem) {
            return Naming(name: url.lastPathComponent, why: "Already has a clear name, so it was left as it is.", paper: facts.paper, usedIntelligence: false, documentDate: facts.date)
        }

        guard hasText else {
            if kind == .photo || kind == .image, let occasion = await Occasions.title(for: fileDate) {
                let body = sanitize(occasion)
                let full = style.dateAtStart ? "\(dateString(fileDate)) \(body)" : "\(body) \(dateString(fileDate))"
                return Naming(name: sanitize(full) + (ext.isEmpty ? "" : ".\(ext)"), why: "Taken on the day of “\(occasion)” in your Calendar or Contacts.", paper: facts.paper, usedIntelligence: false)
            }
            return Naming(name: fallbackName(stem: stem, kind: kind, date: fileDate, ext: ext, style: style), why: "Nothing readable inside, so the name comes from the file's kind and date.", paper: facts.paper, usedIntelligence: false)
        }

        let isMedia = [.audio, .recording, .video].contains(kind)
        var sender = isMedia ? nil : facts.sender
        var title = (facts.paper == .unknown || isMedia) ? "" : facts.paper.label
        var used = false
        if intelligenceAvailable, let ai = await askModel(text) {
            if !ai.sender.isEmpty && !isMedia { sender = ai.sender }
            if !ai.title.isEmpty { title = ai.title }
            used = true
        }

        if title.isEmpty && isMedia { title = spokenTitle(text) }
        if title.isEmpty && (kind == .image || kind == .screenshot || kind == .photo) {
            title = kind == .screenshot ? "Screenshot" : "Image"
        }
        if title.isEmpty { title = kind == .pdf ? "Document" : "Note" }

        var parts: [String] = []
        if let sender, !sender.isEmpty, !title.lowercased().contains(sender.lowercased()) { parts.append(sender) }
        parts.append(title)
        if let amount = facts.amount, [.invoice, .receipt, .bill, .bankStatement, .payslip].contains(facts.paper) {
            parts.append("\(facts.currencySymbol ?? "")\(amount)")
        }
        let date = facts.date ?? fileDate
        let body = parts.joined(separator: " ")
        let namesPeriod = facts.date == nil && body.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) != nil
        let full = namesPeriod ? body : style.dateAtStart ? "\(dateString(date)) \(body)" : "\(body) \(dateString(date))"
        let final = sanitize(full) + (ext.isEmpty ? "" : ".\(ext)")

        var why = "Read the text: "
        var read: [String] = []
        if let sender, !sender.isEmpty { read.append("sender \(sender)") }
        if facts.paper != .unknown { read.append("looks like a \(facts.paper.label.lowercased())") }
        if let amount = facts.amount { read.append("amount \(facts.currencySymbol ?? "")\(amount)") }
        if let d = facts.date { read.append("dated \(dateString(d))") }
        why += read.isEmpty ? "no clear details, so the file's own date was used." : read.joined(separator: ", ") + "."
        return Naming(name: final, why: why, paper: facts.paper, usedIntelligence: used, documentDate: facts.date)
    }

    static let copyNoise = try! NSRegularExpression(pattern: #"(\s\(\d+\)|\scopy(\s\d+)?|\s-\scopy)+$"#, options: .caseInsensitive)

    static func stripCopyNoise(_ stem: String) -> String {
        let range = NSRange(location: 0, length: (stem as NSString).length)
        let cleaned = copyNoise.stringByReplacingMatches(in: stem, range: range, withTemplate: "")
        return cleaned.isEmpty ? stem : cleaned
    }

    static func dateInName(_ stem: String) -> Date? {
        let regex = try! NSRegularExpression(pattern: #"(20\d{2})[-_.](\d{2})[-_.](\d{2})"#)
        let ns = stem as NSString
        guard let m = regex.firstMatch(in: stem, range: NSRange(location: 0, length: ns.length)),
              let y = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))), let d = Int(ns.substring(with: m.range(at: 3))),
              (1...12).contains(mo), (1...31).contains(d) else { return nil }
        return Calendar.current.date(from: DateComponents(year: y, month: mo, day: d))
    }

    static func spokenTitle(_ text: String) -> String {
        let sentences = text.split(whereSeparator: { ".!?\n".contains($0) })
        var words: [String] = []
        for sentence in sentences {
            for word in sentence.split(separator: " ") where words.count < 5 {
                let w = String(word).trimmingCharacters(in: .punctuationCharacters)
                if !w.isEmpty { words.append(w.prefix(1).uppercased() + w.dropFirst()) }
            }
            if words.count >= 3 { break }
        }
        return words.joined(separator: " ")
    }

    static func fallbackName(stem: String, kind: FileKind, date: Date, ext: String, style: NamingStyle) -> String {
        let dated: Set<FileKind> = [.screenshot, .photo, .image, .recording, .audio, .video]
        guard dated.contains(kind) else {
            return sanitize(stripCopyNoise(stem)) + (ext.isEmpty ? "" : ".\(ext)")
        }
        let date = dateInName(stem) ?? date
        let label: String
        switch kind {
        case .screenshot: label = "Screenshot"
        case .photo: label = "Photo"
        case .image: label = "Image"
        case .recording: label = "Recording"
        case .audio: label = "Audio"
        case .video: label = "Video"
        default: label = stem
        }
        let body = isUnclear(stem) ? label : stem
        let full = style.dateAtStart ? "\(dateString(date)) \(body)" : "\(body) \(dateString(date))"
        return sanitize(full) + (ext.isEmpty ? "" : ".\(ext)")
    }

    static func askModel(_ text: String) async -> PaperFacts? {
        let session = LanguageModelSession(instructions: "You read the text of a scanned or digital document and say who it is from and what it is. Use only what is printed. Never invent details.")
        do {
            let response = try await session.respond(to: "Document text:\n\(String(text.prefix(3000)))", generating: PaperFacts.self)
            return response.content
        } catch {
            return nil
        }
    }
}
