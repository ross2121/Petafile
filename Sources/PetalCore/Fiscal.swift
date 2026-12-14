import Foundation

public enum FiscalYear {
    public static func label(for date: Date, startMonth: Int) -> String {
        let cal = Calendar.current
        let year = cal.component(.year, from: date)
        guard startMonth > 1 else { return String(year) }
        let start = cal.component(.month, from: date) >= startMonth ? year : year - 1
        return "FY \(start)-\(String(format: "%02d", (start + 1) % 100))"
    }

    public static func range(startYear: Int, startMonth: Int) -> ClosedRange<Date>? {
        let cal = Calendar.current
        let month = max(1, min(startMonth, 12))
        guard let start = cal.date(from: DateComponents(year: startYear, month: month, day: 1)),
              let end = cal.date(byAdding: .year, value: 1, to: start) else { return nil }
        return start...end.addingTimeInterval(-1)
    }

    public static func parse(_ text: String, startMonth: Int) -> (range: ClosedRange<Date>, matched: String, label: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:fy|financial year|fiscal year|tax year)\s*(\d{4})(?:\s*[-–/]\s*\d{2,4})?"#, options: .caseInsensitive) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let year = Int(ns.substring(with: m.range(at: 1))),
              let range = range(startYear: year, startMonth: startMonth) else { return nil }
        let label = startMonth > 1 ? "FY \(year)-\(String(format: "%02d", (year + 1) % 100))" : String(year)
        return (range, ns.substring(with: m.range), label)
    }
}
