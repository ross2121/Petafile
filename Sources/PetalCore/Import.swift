import Foundation
import ImageIO

public enum PhotoDates {
    public static func taken(_ url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: raw)
    }
}

public struct ImportResult {
    public var copied: Int
    public var skipped: Int
    public var failed: Int
}

public enum CameraImport {
    static let photoExts: Set<String> = ["jpg", "jpeg", "heic", "heif", "png", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"]
    static let videoExts: Set<String> = ["mov", "mp4", "m4v", "mts", "avi"]

    public static func cards(volumesRoot: URL = URL(fileURLWithPath: "/Volumes")) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: volumesRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return urls.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("DCIM").path) }
    }

    public static func media(on volume: URL) -> [URL] {
        let dcim = volume.appendingPathComponent("DCIM", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(at: dcim, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { photoExts.contains($0.pathExtension.lowercased()) || videoExts.contains($0.pathExtension.lowercased()) }
    }

    public static func importMedia(from volume: URL, to destination: URL) -> ImportResult {
        let fm = FileManager.default
        var result = ImportResult(copied: 0, skipped: 0, failed: 0)
        for url in media(on: volume) {
            let ext = url.pathExtension.lowercased()
            let isVideo = videoExts.contains(ext)
            let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
            let date = (isVideo ? nil : PhotoDates.taken(url)) ?? values?.creationDate ?? values?.contentModificationDate ?? Date()
            let cal = Calendar.current
            let year = cal.component(.year, from: date)
            let day = Namer.dateString(date)
            let stamp = DateFormatter()
            stamp.dateFormat = "HH.mm.ss"
            let name = "\(day) \(stamp.string(from: date)) \(url.deletingPathExtension().lastPathComponent).\(url.pathExtension)"
            let folder = destination.appendingPathComponent(isVideo ? "Videos" : "Photos", isDirectory: true)
                .appendingPathComponent(String(year), isDirectory: true).appendingPathComponent(day, isDirectory: true)
            let target = folder.appendingPathComponent(name)
            if let existing = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize, existing == values?.fileSize {
                result.skipped += 1
                continue
            }
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: Mover.uniqueURL(target))
                result.copied += 1
            } catch {
                result.failed += 1
            }
        }
        return result
    }
}

public struct Occasion {
    public var title: String
    public var start: Date
    public var allDay: Bool
    public init(title: String, start: Date, allDay: Bool) {
        self.title = title
        self.start = start
        self.allDay = allDay
    }
}

public protocol OccasionProvider {
    func occasions(on day: Date) async -> [Occasion]
}

public enum Occasions {
    public nonisolated(unsafe) static var provider: OccasionProvider?

    static let celebratory = ["birthday", "anniversary", "wedding", "party", "trip", "vacation", "holiday", "graduation", "concert", "festival", "reunion", "picnic", "hike", "camping", "baby shower", "farewell", "dinner", "diwali", "christmas", "new year", "eid", "holi", "thanksgiving", "match", "game"]

    public static func pick(from events: [Occasion]) -> String? {
        let scored = events.compactMap { event -> (String, Int)? in
            let lower = event.title.lowercased()
            guard let hit = celebratory.firstIndex(where: { lower.contains($0) }) else { return nil }
            return (event.title, (event.allDay ? 100 : 0) + (celebratory.count - hit))
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    public static func title(for date: Date) async -> String? {
        guard let provider else { return nil }
        return pick(from: await provider.occasions(on: date))
    }
}
