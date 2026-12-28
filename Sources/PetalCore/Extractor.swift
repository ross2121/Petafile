import Foundation

public enum PaperType: String, Codable, CaseIterable {
    case invoice, receipt, bill, bankStatement, taxDocument, ticket, booking, contract, payslip
    case resume, medical, insurance, identity, letter, manual, notes, unknown

    public var label: String {
        switch self {
        case .invoice: return "Invoice"
        case .receipt: return "Receipt"
        case .bill: return "Bill"
        case .bankStatement: return "Bank statement"
        case .taxDocument: return "Tax document"
        case .ticket: return "Ticket"
        case .booking: return "Booking"
        case .contract: return "Contract"
        case .payslip: return "Payslip"
        case .resume: return "Resume"
        case .medical: return "Medical"
        case .insurance: return "Insurance"
        case .identity: return "ID"
        case .letter: return "Letter"
        case .manual: return "Manual"
        case .notes: return "Notes"
        case .unknown: return "Document"
        }
    }

    public var folder: String {
        switch self {
        case .invoice, .receipt, .bill, .bankStatement, .payslip: return "Finance"
        case .taxDocument: return "Tax"
        case .ticket, .booking: return "Travel"
        case .contract: return "Contracts"
        case .resume: return "Work"
        case .medical, .insurance: return "Health"
        case .identity: return "Identity"
        case .letter, .notes: return "Documents"
        case .manual: return "Manuals"
        case .unknown: return "Documents"
        }
    }
}

public struct Extracted {
    public var paper: PaperType
    public var amount: String?
    public var currencySymbol: String?
    public var date: Date?
    public var sender: String?
    public var languages: [String]
}

public enum Extractor {
    static let keywords: [(PaperType, [String])] = [
        (.payslip, ["payslip", "pay slip", "salary slip", "net pay", "gehaltsabrechnung", "給与明細"]),
        (.bankStatement, ["account statement", "bank statement", "statement period", "opening balance", "closing balance", "kontoauszug", "extracto bancario"]),
        (.taxDocument, ["form 16", "w-2", "1099", "tax return", "income tax", "assessment year", "steuerbescheid", "gst", "tax invoice no", "itr"]),
        (.ticket, ["boarding pass", "e-ticket", "eticket", "departure", "gate", "flight", "pnr", "seat"]),
        (.booking, ["booking confirmation", "reservation", "check-in", "check-out", "confirmation number", "itinerary"]),
        (.insurance, ["policy number", "premium", "insured", "coverage", "claim"]),
        (.medical, ["prescription", "diagnosis", "patient", "lab report", "dosage", "clinic", "hospital"]),
        (.identity, ["passport", "driver license", "driving licence", "aadhaar", "date of birth", "national id"]),
        (.contract, ["agreement", "hereby", "terms and conditions", "parties", "witnesseth", "signature"]),
        (.resume, ["curriculum vitae", "resume", "work experience", "education", "skills"]),
        (.receipt, ["receipt", "thank you for your purchase", "payment received", "paid", "change due", "cash"]),
        (.invoice, ["invoice", "bill to", "amount due", "due date", "invoice no", "rechnung", "factura"]),
        (.bill, ["electricity", "water bill", "gas bill", "utility", "meter", "units consumed", "your bill", "bill date", "statement of charges"]),
        (.manual, ["user manual", "user guide", "installation guide", "quick start"]),
        (.notes, ["meeting notes", "agenda", "action items", "minutes"]),
    ]

    public static func extract(_ text: String) -> Extracted {
        let lower = text.lowercased()
        var scores: [PaperType: Int] = [:]
        for (type, words) in keywords {
            for word in words where lower.contains(word) { scores[type, default: 0] += 1 }
        }
        let best = scores.max { $0.value < $1.value }
        let paper: PaperType = (best?.value ?? 0) > 0 ? best!.key : .unknown
        let money = amount(in: text)
        return Extracted(
            paper: paper,
            amount: money?.value,
            currencySymbol: money?.symbol,
            date: date(in: text),
            sender: sender(in: text),
            languages: languages(of: text)
        )
    }

    static let amountPattern = try! NSRegularExpression(
        pattern: #"(?:(?<sym>[$€£₹¥])\s?|(?<code>USD|EUR|GBP|INR|JPY|Rs\.?)\s?)(?<num>\d{1,3}(?:[, ]\d{3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)"#
    )

    static func amount(in text: String) -> (symbol: String, value: String)? {
        let ns = text as NSString
        let matches = amountPattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var candidates: [(symbol: String, value: String, number: Double, priority: Int)] = []
        for match in matches {
            let symRange = match.range(withName: "sym")
            let codeRange = match.range(withName: "code")
            let numRange = match.range(withName: "num")
            guard numRange.location != NSNotFound else { continue }
            var symbol = symRange.location != NSNotFound ? ns.substring(with: symRange) : ""
            if symbol.isEmpty, codeRange.location != NSNotFound {
                switch ns.substring(with: codeRange).lowercased().prefix(2) {
                case "us": symbol = "$"
                case "eu": symbol = "€"
                case "gb": symbol = "£"
                case "in", "rs": symbol = "₹"
                case "jp": symbol = "¥"
                default: symbol = ""
                }
            }
            let raw = ns.substring(with: numRange)
            let normalized = raw.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
            guard let number = Double(normalized) else { continue }
            let contextStart = max(0, match.range.location - 40)
            let context = ns.substring(with: NSRange(location: contextStart, length: match.range.location - contextStart)).lowercased()
            var priority = 0
            for hint in ["grand total", "total due", "amount due", "balance due", "total", "amount", "net payable", "payable"] where context.contains(hint) {
                priority = max(priority, hint.hasPrefix("grand") || hint.contains("due") || hint.contains("payable") ? 3 : 2)
            }
            candidates.append((symbol, formatted(number), number, priority))
        }
        guard !candidates.isEmpty else { return nil }
        let top = candidates.max { lhs, rhs in
            lhs.priority != rhs.priority ? lhs.priority < rhs.priority : lhs.number < rhs.number
        }!
        return (top.symbol, top.value)
    }

    static func formatted(_ number: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: number)) ?? String(number)
    }

    static let yearRange = try! NSRegularExpression(pattern: #"^\s*(?:19|20)\d{2}\s*[-–/]\s*\d{2,4}\s*$"#)
    static let dateLabels = ["date", "dated", "issued", "issue", "invoice date", "bill date", "statement date", "billing date", "purchased", "paid on", "on"]

    static let isoDate = try! NSRegularExpression(pattern: #"\b((?:19|20)\d{2})[-/.](0?[1-9]|1[0-2])[-/.](0?[1-9]|[12]\d|3[01])\b"#)

    static func date(in text: String) -> Date? {
        let (ns, found) = dates(in: text)
        for entry in found {
            let start = max(0, entry.location - 24)
            let before = ns.substring(with: NSRange(location: start, length: entry.location - start)).lowercased()
            let trimmed = before.trimmingCharacters(in: CharacterSet(charactersIn: " :-\t\n"))
            if dateLabels.contains(where: { trimmed.hasSuffix($0) }) { return entry.date }
        }
        return found.first?.date
    }

    public static func latestDate(in text: String) -> Date? {
        dates(in: text).found.map(\.date).max()
    }

    static func dates(in text: String) -> (ns: NSString, found: [(location: Int, date: Date)]) {
        let sample = String(text.prefix(4000))
        let ns = sample as NSString
        let full = NSRange(location: 0, length: ns.length)
        let now = Date()
        let floor = Calendar.current.date(byAdding: .year, value: -15, to: now) ?? now
        let ceiling = Calendar.current.date(byAdding: .year, value: 1, to: now) ?? now
        var found: [(location: Int, date: Date)] = []

        for m in isoDate.matches(in: sample, range: full) {
            if let y = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))), let d = Int(ns.substring(with: m.range(at: 3))),
               let date = Calendar.current.date(from: DateComponents(year: y, month: mo, day: d)), date > floor, date < ceiling {
                found.append((m.range.location, date))
            }
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            for match in detector.matches(in: sample, range: full) {
                guard let date = match.date, date > floor, date < ceiling else { continue }
                let matched = ns.substring(with: match.range)
                if yearRange.firstMatch(in: matched, range: NSRange(location: 0, length: (matched as NSString).length)) != nil { continue }
                if found.contains(where: { abs($0.location - match.range.location) < 3 }) { continue }
                found.append((match.range.location, date))
            }
        }
        found.sort { $0.location < $1.location }
        return (ns, found)
    }

    static let genericLead: Set<String> = [
        "invoice", "receipt", "bill", "statement", "page", "tax invoice", "date", "total", "amount", "customer copy", "original",
    ]

    static func sender(in text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        for line in lines.prefix(12) {
            guard line.count >= 3, line.count <= 48 else { continue }
            let lower = line.lowercased()
            if genericLead.contains(lower) { continue }
            let letters = line.filter(\.isLetter).count
            guard letters >= 3, Double(letters) / Double(line.count) > 0.6 else { continue }
            if lower.contains("@") || lower.contains("http") || lower.hasPrefix("www") { continue }
            return line
        }
        return nil
    }

    static func languages(of text: String) -> [String] {
        var found: [String] = []
        let scalars = text.unicodeScalars
        if scalars.contains(where: { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }) { found.append("ja") }
        if scalars.contains(where: { (0x0900...0x097F).contains($0.value) }) { found.append("hi") }
        let lower = text.lowercased()
        if lower.contains(" der ") && lower.contains(" und ") { found.append("de") }
        if lower.contains(" el ") && lower.contains(" de ") { found.append("es") }
        return found.isEmpty ? ["en"] : found
    }
}
