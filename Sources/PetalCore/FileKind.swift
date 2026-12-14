import Foundation
import UniformTypeIdentifiers

public enum FileKind: String, Codable, CaseIterable {
    case pdf, document, spreadsheet, presentation, text, ebook
    case image, screenshot, photo, design
    case video, audio, recording
    case archive, installer, disk, code, font, data, app, other

    public static func detect(_ url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        switch ext {
        case "pdf": return .pdf
        case "doc", "docx", "pages", "rtf", "odt": return .document
        case "xls", "xlsx", "numbers", "ods": return .spreadsheet
        case "ppt", "pptx", "key", "odp": return .presentation
        case "txt", "md", "markdown": return .text
        case "epub", "mobi": return .ebook
        case "psd", "ai", "sketch", "fig", "xd", "afdesign": return .design
        case "dmg": return .installer
        case "pkg": return .installer
        case "iso", "img": return .disk
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz": return .archive
        case "ttf", "otf", "woff", "woff2": return .font
        case "csv", "json", "xml", "sqlite", "db", "yaml", "yml": return .data
        case "swift", "rs", "py", "js", "ts", "tsx", "jsx", "go", "java", "c", "cpp", "h", "rb", "sh", "html", "css", "sol": return .code
        case "app": return .app
        case "m4a", "aac":
            return name.contains("recording") || name.contains("voice") || name.hasPrefix("new recording") ? .recording : .audio
        case "mp3", "wav", "flac", "aiff", "ogg":
            return name.contains("recording") || name.contains("voice") ? .recording : .audio
        default: break
        }
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .image) {
                if name.hasPrefix("screenshot") || name.hasPrefix("screen shot") || name.hasPrefix("cleanshot") { return .screenshot }
                if name.hasPrefix("img_") || name.hasPrefix("dsc") || name.hasPrefix("pxl_") || name.hasPrefix("dji_") { return .photo }
                return .image
            }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .sourceCode) { return .code }
            if type.conforms(to: .archive) { return .archive }
        }
        return .other
    }

    public var isReadable: Bool {
        switch self {
        case .pdf, .document, .text, .image, .screenshot, .photo, .spreadsheet, .presentation, .data, .audio, .recording, .video: return true
        default: return false
        }
    }
}
