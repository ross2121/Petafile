import SwiftUI
import QuickLook
import PetalCore

struct BrowseView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var index: SearchIndex
    @State private var filter = ""
    @State private var selection: String?
    @State private var preview: URL?

    init(index: SearchIndex) { self.index = index }

    var docs: [IndexedDoc] {
        let all = index.docs.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return f.isEmpty ? all : all.filter { $0.name.lowercased().contains(f) || $0.path.lowercased().contains(f) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "folder").foregroundStyle(.secondary)
                TextField("Filter by name or folder", text: $filter).textFieldStyle(.plain)
                Spacer()
                Text("\(docs.count) files").foregroundStyle(.secondary).font(.caption)
            }
            .padding()
            Divider()
            if docs.isEmpty {
                ContentUnavailableView("No files yet", systemImage: "folder", description: Text("Choose a folder on the Sort page, then they show up here."))
            } else {
                List(docs, selection: $selection) { doc in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: doc.path)).resizable().frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(doc.name)
                            Text(relative(doc.path)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        }
                    }
                    .tag(doc.path)
                    .contextMenu {
                        Button("Quick Look") { preview = URL(fileURLWithPath: doc.path) }
                        Button("Summarise and translate") { model.summaryTarget = URL(fileURLWithPath: doc.path) }
                        Button("Show in Finder") { model.reveal(doc.path) }
                    }
                }
                .onKeyPress(.space) {
                    if let selection { preview = URL(fileURLWithPath: selection) }
                    return .handled
                }
                .quickLookPreview($preview, in: docs.map { URL(fileURLWithPath: $0.path) })
            }
            if let selection {
                Divider()
                HStack {
                    Text(URL(fileURLWithPath: selection).lastPathComponent).lineLimit(1)
                    Spacer()
                    Button("Quick Look") { preview = URL(fileURLWithPath: selection) }
                    Button("Summarise and translate") { model.summaryTarget = URL(fileURLWithPath: selection) }
                    Button("Show in Finder") { model.reveal(selection) }
                }
                .padding(8)
            }
        }
    }

    func relative(_ path: String) -> String {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().resolvingSymlinksInPath().path
        guard let root = model.root?.resolvingSymlinksInPath().path, parent.hasPrefix(root) else { return parent }
        let rel = String(parent.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return rel.isEmpty ? String(localized: "Top level") : rel
    }
}

struct SummarySheet: View {
    @EnvironmentObject var model: AppModel
    let url: URL
    @State private var summary: Summary?
    @State private var loading = true
    @State private var language = "Spanish"
    @State private var translation: TranslatedText?
    @State private var translating = false
    let languages = ["Spanish", "German", "Japanese", "Hindi", "French", "Portuguese", "Italian"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(url.lastPathComponent).font(.caption).foregroundStyle(.secondary)
            if loading {
                ProgressView("Reading")
            } else if let summary {
                Text(summary.title).font(.title3.bold())
                ForEach(Array(summary.points.enumerated()), id: \.offset) { _, point in
                    Label(point, systemImage: "circle.fill").labelStyle(BulletStyle())
                }
                if !summary.usedIntelligence {
                    Text("Apple Intelligence is off, so these are the first sentences.").font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                HStack {
                    Picker("Translate into", selection: $language) { ForEach(languages, id: \.self) { Text($0) } }.frame(width: 240)
                    Button("Translate") { translate(summary) }.disabled(translating)
                    if translating { ProgressView().controlSize(.small) }
                }
                if let translation {
                    Text(translation.text).textSelection(.enabled)
                    if !translation.figuresKept {
                        Label("Some figures changed in translation. Check them against the original.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            } else {
                Text("There is not enough readable text in this file to summarise.").foregroundStyle(.secondary)
            }
            Spacer()
            HStack { Spacer(); Button("Done") { model.summaryTarget = nil }.keyboardShortcut(.defaultAction) }
        }
        .padding()
        .frame(width: 520, height: 420)
        .task {
            summary = await Summarizer.summarize(file: url)
            loading = false
        }
    }

    func translate(_ summary: Summary) {
        translating = true
        let text = ([summary.title] + summary.points).joined(separator: "\n")
        Task {
            translation = await Summarizer.translate(text, to: language)
            translating = false
        }
    }
}

struct BulletStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: 5)).foregroundStyle(.secondary)
            configuration.title
        }
    }
}
