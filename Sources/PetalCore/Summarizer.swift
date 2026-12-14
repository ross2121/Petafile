import Foundation
import FoundationModels

@Generable
struct SummaryResult {
    @Guide(description: "A title of at most six words.")
    var title: String
    @Guide(description: "Three short points, each one sentence, using only what the text says.", .count(3))
    var points: [String]
}

public struct Summary {
    public var title: String
    public var points: [String]
    public var usedIntelligence: Bool
}

public enum Summarizer {
    public static func summarize(file url: URL) async -> Summary? {
        let kind = FileKind.detect(url)
        let text = await Reader.read(url, kind: kind)
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20 else { return nil }
        return await summarize(text, fallbackTitle: url.deletingPathExtension().lastPathComponent)
    }

    public static func summarize(_ text: String, fallbackTitle: String = "Summary") async -> Summary {
        if Namer.intelligenceAvailable {
            let session = LanguageModelSession(instructions: "Summarise the text faithfully. Never add facts that are not in it.")
            if let response = try? await session.respond(to: String(text.prefix(6000)), generating: SummaryResult.self) {
                let points = response.content.points.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if !points.isEmpty { return Summary(title: response.content.title, points: points, usedIntelligence: true) }
            }
        }
        return extractive(text, title: fallbackTitle)
    }

    static func extractive(_ text: String, title: String) -> Summary {
        let sentences = text.replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { ".!?".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.split(separator: " ").count >= 4 }
        return Summary(title: title, points: Array(sentences.prefix(3)).map { $0 + "." }, usedIntelligence: false)
    }

    public static func translate(_ text: String, to language: String) async -> TranslatedText? {
        guard Namer.intelligenceAvailable else { return nil }
        let session = LanguageModelSession(instructions: "Translate the user's text into \(language). Reply with the translation only, keeping numbers, names, dates and amounts exactly as written.")
        guard let out = try? await session.respond(to: String(text.prefix(4000))).content.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let wanted = Ask.figures(in: text).map { $0.replacingOccurrences(of: ",", with: "") }
        let have = out.replacingOccurrences(of: ",", with: "")
        return TranslatedText(text: out, figuresKept: wanted.allSatisfy { have.contains($0) })
    }
}

public struct TranslatedText {
    public var text: String
    public var figuresKept: Bool
}
