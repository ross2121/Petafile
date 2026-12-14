import Foundation

public struct HistoryEntry: Codable, Identifiable, Equatable {
    public var id: UUID
    public var batchID: UUID
    public var date: Date
    public var oldPath: String
    public var newPath: String
    public var reason: String
    public var undone: Bool
    public var kind: FileKind? = nil
    public var paper: PaperType? = nil
}

public final class History: ObservableObject {
    @Published public private(set) var entries: [HistoryEntry] = []
    let storeURL: URL

    public init(storeURL: URL? = nil) {
        if let storeURL {
            self.storeURL = storeURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Petalfile", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.storeURL = base.appendingPathComponent("history.json")
        }
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: storeURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(entries) { try? data.write(to: storeURL, options: .atomic) }
    }

    func append(_ entry: HistoryEntry) {
        entries.append(entry)
        save()
    }

    func markUndone(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].undone = true
        save()
    }

    public var batches: [(id: UUID, date: Date, entries: [HistoryEntry])] {
        Dictionary(grouping: entries, by: \.batchID)
            .map { (id: $0.key, date: $0.value.map(\.date).min() ?? Date(), entries: $0.value) }
            .sorted { $0.date > $1.date }
    }

    public func entry(forCurrentPath path: String) -> HistoryEntry? {
        entries.last { !$0.undone && $0.newPath == path }
    }
}
