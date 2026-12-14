import AppIntents
import PetalCore

@MainActor
private func sharedHistory() -> History { AppModel.shared?.history ?? History() }

struct SortFolderIntent: AppIntent {
    static let title: LocalizedStringResource = "Sort Folder"
    static let description = IntentDescription("Reads every loose file in a folder, names it by what is inside and files it. Everything can be undone from History.")

    @Parameter(title: "Folder", supportedContentTypes: [.folder])
    var folder: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Sort \(\.$folder)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let url = folder.fileURL else { throw $folder.needsValueError("Choose a folder to sort.") }
        let outcome = await Operations.sortFolder(url, settings: Operations.loadSettings(), history: sharedHistory())
        return .result(value: outcome.moved, dialog: "Sorted \(outcome.moved) files in \(url.lastPathComponent).")
    }
}

struct SortDownloadsIntent: AppIntent {
    static let title: LocalizedStringResource = "Sort Downloads"
    static let description = IntentDescription("Sorts your Downloads folder. Everything can be undone from History.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let outcome = await Operations.sortFolder(downloads, settings: Operations.loadSettings(), history: sharedHistory())
        return .result(value: outcome.moved, dialog: "Sorted \(outcome.moved) files in Downloads.")
    }
}

struct FindFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Files"
    static let description = IntentDescription("Searches your sorted files by meaning, like “flight to Tokyo” or “pdf bills last month”.")

    @Parameter(title: "Search")
    var query: String

    static var parameterSummary: some ParameterSummary { Summary("Find files matching \(\.$query)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let index = AppModel.shared?.index ?? SearchIndex()
        let files = Operations.find(query, index: index).map { IntentFile(fileURL: $0) }
        return .result(value: files)
    }
}

struct PetalfileShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SortDownloadsIntent(), phrases: ["Sort my Downloads with \(.applicationName)", "Tidy Downloads with \(.applicationName)"], shortTitle: "Sort Downloads", systemImageName: "leaf")
        AppShortcut(intent: SortFolderIntent(), phrases: ["Sort a folder with \(.applicationName)"], shortTitle: "Sort Folder", systemImageName: "folder.badge.gearshape")
        AppShortcut(intent: FindFilesIntent(), phrases: ["Find files with \(.applicationName)"], shortTitle: "Find Files", systemImageName: "magnifyingglass")
    }
}
