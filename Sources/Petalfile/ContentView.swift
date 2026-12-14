import SwiftUI
import PetalCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $model.section) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            switch model.section {
            case .sort: SortView()
            case .history: HistoryView()
            }
        }
    }
}

struct SortView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.root == nil {
                empty
            } else if model.scanning {
                VStack(spacing: 12) {
                    ProgressView(value: Double(model.progress.done), total: Double(max(model.progress.total, 1)))
                        .frame(width: 280)
                    Text("Reading \(model.progress.done) of \(model.progress.total)")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.items.isEmpty {
                ContentUnavailableView("Nothing to sort", systemImage: "checkmark.seal", description: Text("This folder has no loose files."))
            } else {
                list
            }
            if let banner = model.banner {
                Divider()
                Text(banner).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.thinMaterial)
            }
        }
    }

    var header: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(model.root?.lastPathComponent ?? "Choose a folder").font(.title2.bold())
                Text(Namer.intelligenceAvailable ? "Apple Intelligence on" : "Apple Intelligence off, using rules")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Only unclear names", isOn: $model.settings.naming.onlyUnclear)
            Toggle("Date first", isOn: $model.settings.naming.dateAtStart)
            Button("Choose folder") { model.chooseFolder() }
            Button("Rescan") { Task { await model.scan() } }.disabled(model.root == nil || model.scanning)
            Button("Sort \(model.movable.count) files") { model.sort() }
                .buttonStyle(.borderedProminent)
                .disabled(model.movable.isEmpty || model.scanning)
        }
        .padding()
    }

    var empty: some View {
        ContentUnavailableView {
            Label("Choose a folder", systemImage: "folder.badge.plus")
        } description: {
            Text("Downloads, Desktop, or any folder you like.")
        } actions: {
            Button("Choose folder") { model.chooseFolder() }.buttonStyle(.borderedProminent)
        }
    }

    var list: some View {
        List {
            ForEach($model.items) { $item in
                PlanRow(item: $item)
            }
        }
    }
}

struct PlanRow: View {
    @Binding var item: PlanItem
    @State private var showWhy = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: $item.isSelected).labelsHidden().disabled(item.skipReason != nil)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.oldName).font(.caption).foregroundStyle(.secondary).strikethrough(item.renamed && item.skipReason == nil)
                if item.skipReason == nil {
                    TextField("Name", text: $item.newName).textFieldStyle(.plain).font(.body.weight(.medium))
                } else {
                    Text(item.skipReason ?? "").font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if item.skipReason == nil {
                Label(item.folderPath.isEmpty ? "Stays here" : item.folderPath, systemImage: "folder")
                    .font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                Button { showWhy.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showWhy) { Text(item.why).padding().frame(width: 280) }
            }
        }
        .padding(.vertical, 3)
        .opacity(item.skipReason == nil ? 1 : 0.55)
    }
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HistoryList(history: model.history)
    }
}

struct HistoryList: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var history: History

    var body: some View {
        if history.entries.isEmpty {
            ContentUnavailableView("No history yet", systemImage: "clock", description: Text("Every rename and move is kept here, so you can put it back."))
        } else {
            List {
                ForEach(history.batches, id: \.id) { batch in
                    SwiftUI.Section {
                        ForEach(batch.entries) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(URL(fileURLWithPath: entry.oldPath).lastPathComponent).font(.caption).foregroundStyle(.secondary)
                                    Text(URL(fileURLWithPath: entry.newPath).lastPathComponent).strikethrough(entry.undone)
                                    Text(URL(fileURLWithPath: entry.newPath).deletingLastPathComponent().path)
                                        .font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                                }
                                Spacer()
                                Button("Show") { model.reveal(entry.undone ? entry.oldPath : entry.newPath) }
                                Button("Undo") { model.undo(entry: entry) }.disabled(entry.undone)
                            }
                        }
                    } header: {
                        HStack {
                            Text(batch.date.formatted(date: .abbreviated, time: .shortened))
                            Text("\(batch.entries.count) files").foregroundStyle(.secondary)
                            Spacer()
                            Button("Undo all") { model.undo(batch: batch.id) }
                                .disabled(batch.entries.allSatisfy(\.undone))
                        }
                    }
                }
            }
        }
    }
}
