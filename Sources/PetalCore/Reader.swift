import Foundation
import PDFKit
import Vision
import AppKit

public enum Reader {
    public static func read(_ url: URL, kind: FileKind) async -> String {
        switch kind {
        case .pdf: return await readPDF(url)
        case .image, .screenshot, .photo: return await ocr(url: url)
        case .audio, .recording, .video: return await Transcriber.transcribe(url, kind: kind)?.text ?? ""
        case .text, .data: return readPlain(url)
        case .document:
            if url.pathExtension.lowercased() == "rtf" { return readRTF(url) }
            return readPlain(url)
        default: return ""
        }
    }

    static func readPlain(_ url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 16_000)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func readRTF(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url),
              let attributed = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        else { return "" }
        return String(attributed.string.prefix(16_000))
    }

    static func readPDF(_ url: URL) async -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        var text = ""
        for index in 0..<min(doc.pageCount, 3) {
            text += (doc.page(at: index)?.string ?? "") + "\n"
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 30 { return String(text.prefix(16_000)) }
        guard let page = doc.page(at: 0) else { return text }
        let size = page.bounds(for: .mediaBox).size
        let scale: CGFloat = 2
        let image = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return text }
        return await recognize(cg)
    }

    static func ocr(url: URL) async -> String {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "" }
        return await recognize(image)
    }

    static func recognize(_ image: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let lines = (request.results as? [VNRecognizedTextObservation])?
                    .compactMap { $0.topCandidates(1).first?.string } ?? []
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["en-US", "ja-JP", "es-ES", "de-DE", "hi-IN", "mr-IN"]
            do {
                try VNImageRequestHandler(cgImage: image).perform([request])
            } catch {
                continuation.resume(returning: "")
            }
        }
    }
}
