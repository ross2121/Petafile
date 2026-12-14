import Foundation

public enum Operations {
    public static func sortFolder(_ root: URL, settings: SortSettings, history: History) async -> MoveOutcome {
        let plan = await Planner.plan(root: root, settings: settings)
        return Mover.apply(plan, root: root, history: history)
    }

    public static func find(_ query: String, index: SearchIndex, limit: Int = 10) -> [URL] {
        index.search(query, limit: limit * 2)
            .map { URL(fileURLWithPath: $0.doc.path) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .prefix(limit)
            .map { $0 }
    }

    public static func loadSettings(defaults: UserDefaults = .standard) -> SortSettings {
        guard let data = defaults.data(forKey: "settings"), let saved = try? JSONDecoder().decode(SortSettings.self, from: data) else { return SortSettings() }
        return saved
    }
}
