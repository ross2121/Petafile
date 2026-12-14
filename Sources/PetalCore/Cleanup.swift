import Foundation
import CoreServices

public enum CleanupKind: String, Codable, CaseIterable {
    case installer = "Installers already installed"
    case oldScreenshot = "Old screenshots"
    case large = "Large files"
    case stale = "Untouched for months"

    public var folder: String {
        switch self {
        case .installer: return "Installers"
        case .oldScreenshot: return "Screenshots"
        case .large: return "Large"
        case .stale: return "Untouched"
        }
    }
}

public struct CleanupItem: Identifiable {
    public var id = UUID()
    public var url: URL
    public var kind: CleanupKind
    public var size: Int64
    public var lastUsed: Date
    public var reason: String
    public var isSelected = true
}

public struct CleanupThresholds {
    public var screenshotDays = 30
    public var staleDays = 180
    public var largeBytes: Int64 = 500_000_000
    public var applicationsDirs: [URL] = [URL(fileURLWithPath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    public init() {}
}

public enum Cleanup {
    public static let archiveFolder = "Old files"

    static func installedAppNames(_ dirs: [URL]) -> [String] {
        dirs.flatMap { dir in
            ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
                .filter { $0.hasSuffix(".app") }
                .map { String($0.dropLast(4)).lowercased() }
        }
    }

    static func normalized(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter }
    }

    public static func scan(root: URL, now: Date = Date(), thresholds: CleanupThresholds = CleanupThresholds()) -> [CleanupItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentAccessDateKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        let apps = installedAppNames(thresholds.applicationsDirs).map(normalized)
        var items: [CleanupItem] = []
        let day: TimeInterval = 86_400
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isDirectory == true || values.isPackage == true {
                if url.lastPathComponent == archiveFolder || Planner.isProject(url) { enumerator.skipDescendants() }
                continue
            }
            let size = Int64(values.fileSize ?? 0)
            let modified = values.contentModificationDate ?? now
            let spotlightUsed = MDItemCreateWithURL(nil, url as CFURL).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            let lastUsed = max(modified, spotlightUsed ?? .distantPast)
            let age = now.timeIntervalSince(lastUsed)
            let kind = FileKind.detect(url)

            if kind == .installer {
                let stem = normalized(url.deletingPathExtension().lastPathComponent)
                if let app = apps.first(where: { !$0.isEmpty && stem.hasPrefix($0) }) {
                    items.append(CleanupItem(url: url, kind: .installer, size: size, lastUsed: lastUsed, reason: "\(app.capitalized) is already installed."))
                    continue
                }
                if age > 30 * day {
                    items.append(CleanupItem(url: url, kind: .installer, size: size, lastUsed: lastUsed, reason: "Installer not opened in over a month."))
                    continue
                }
            }
            if kind == .screenshot, age > Double(thresholds.screenshotDays) * day {
                items.append(CleanupItem(url: url, kind: .oldScreenshot, size: size, lastUsed: lastUsed, reason: "Screenshot older than \(thresholds.screenshotDays) days."))
                continue
            }
            if size >= thresholds.largeBytes {
                items.append(CleanupItem(url: url, kind: .large, size: size, lastUsed: lastUsed, reason: "Takes \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))."))
                continue
            }
            if age > Double(thresholds.staleDays) * day {
                items.append(CleanupItem(url: url, kind: .stale, size: size, lastUsed: lastUsed, reason: "Not opened in \(Int(age / day / 30)) months."))
            }
        }
        return items.sorted { $0.size > $1.size }
    }

    @discardableResult
    public static func archive(_ items: [CleanupItem], root: URL, history: History, folder customFolder: String? = nil) -> MoveOutcome {
        let fm = FileManager.default
        let batch = UUID()
        var moved = 0
        var failed: [(String, String)] = []
        for item in items where item.isSelected {
            let folder = root.appendingPathComponent(archiveFolder, isDirectory: true).appendingPathComponent(customFolder ?? item.kind.folder, isDirectory: true)
            let target = Mover.uniqueURL(folder.appendingPathComponent(item.url.lastPathComponent))
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                try fm.moveItem(at: item.url, to: target)
                history.append(HistoryEntry(id: UUID(), batchID: batch, date: Date(), oldPath: item.url.path, newPath: target.path, reason: item.reason, undone: false))
                moved += 1
            } catch {
                failed.append((item.url.lastPathComponent, error.localizedDescription))
            }
        }
        return MoveOutcome(moved: moved, failed: failed, batchID: batch)
    }
}
