import Foundation
import AVFoundation
import Speech

public struct TranscriptSegment: Codable, Equatable {
    public var start: TimeInterval
    public var text: String
}

public struct Transcript {
    public var text: String
    public var segments: [TranscriptSegment]
}

public enum Transcriber {
    public static let maxSeconds: TimeInterval = 300

    public static func transcribe(_ url: URL, kind: FileKind, locale: Locale = Locale(identifier: "en-US")) async -> Transcript? {
        guard SpeechTranscriber.isAvailable else { return nil }
        var source = url
        var cleanup: URL?
        if kind == .video {
            guard let audio = await extractAudio(from: url) else { return nil }
            source = audio
            cleanup = audio
        }
        defer { if let cleanup { try? FileManager.default.removeItem(at: cleanup) } }
        for _ in 0..<2 {
            if let transcript = try? await run(source, locale: locale), !transcript.text.isEmpty { return transcript }
        }
        return nil
    }

    static func run(_ url: URL, locale: Locale) async throws -> Transcript {
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collector = Task { () -> [TranscriptSegment] in
            var out: [TranscriptSegment] = []
            for try await result in transcriber.results where result.isFinal {
                let start = result.text.runs.compactMap { $0.audioTimeRange?.start.seconds }.first ?? 0
                out.append(TranscriptSegment(start: start, text: String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            return out
        }
        let file = try AVAudioFile(forReading: url)
        if let last = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        let segments = try await collector.value.filter { !$0.text.isEmpty && $0.start <= maxSeconds }
        return Transcript(text: segments.map(\.text).joined(separator: " "), segments: segments)
    }

    static func extractAudio(from url: URL) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { return nil }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("petal-\(UUID().uuidString).m4a")
        session.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: maxSeconds, preferredTimescale: 600))
        do {
            try await session.export(to: out, as: .m4a)
            return out
        } catch {
            return nil
        }
    }
}
