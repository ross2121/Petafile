import SwiftUI
import PetalCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $model.section) { section in
                Label(LocalizedStringKey(section.rawValue), systemImage: section.icon).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .safeAreaInset(edge: .bottom) {
                SeasonBranch().padding(.horizontal, 8).padding(.bottom, 6)
            }
        } detail: {
            switch model.section {
            case .sort: SortView()
            case .browse: BrowseView(index: model.index)
            case .search: SearchView()
            case .cleanup: CleanupView()
            case .collections: CollectionsView()
            case .rules: RulesView()
            case .history: HistoryView()
            }
        }
        .overlay(alignment: .top) {
            if model.showCommandBar {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.25).ignoresSafeArea().onTapGesture { model.showCommandBar = false }
                    CommandBar().padding(.top, 70)
                }
            }
        }
        .sheet(item: Binding(get: { model.pendingCommand.map { PlanBox(plan: $0) } }, set: { if $0 == nil { model.pendingCommand = nil } })) { box in
            CommandPreviewSheet(plan: box.plan)
        }
        .sheet(item: Binding(get: { model.summaryTarget.map { URLBox(url: $0) } }, set: { if $0 == nil { model.summaryTarget = nil } })) { box in
            SummarySheet(url: box.url)
        }
    }
}

struct PlanBox: Identifiable {
    var plan: CommandPlan
    var id: UUID { plan.moves.first?.id ?? UUID() }
}

struct URLBox: Identifiable {
    var url: URL
    var id: String { url.path }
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
                HStack {
                    Text(banner)
                    Spacer()
                    if !model.lastAutoSorted.isEmpty { Button("Undo") { model.undoLastAutoSort() } }
                    if model.lastCommandBatch != nil { Button("Undo command") { model.undoLastCommand() } }
                    if let bundle = model.lastBundle { Button("Show zip") { model.reveal(bundle.path); model.lastBundle = nil } }
                }
                .padding(8).background(.thinMaterial)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { if model.root != nil && model.items.isEmpty { await model.scan() } }
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.root?.lastPathComponent ?? String(localized: "Choose a folder")).font(.title2.bold()).lineLimit(1)
                    Text(Namer.intelligenceAvailable ? String(localized: "Apple Intelligence on") : String(localized: "Apple Intelligence off, using rules"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose folder") { model.chooseFolder() }
                Button("Rescan") { Task { await model.scan() } }.disabled(model.root == nil || model.scanning)
                Button("Sort \(model.movable.count) files") { model.sort() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.movable.isEmpty || model.scanning)
            }
            HStack(spacing: 18) {
                Toggle("Auto-sort", isOn: $model.autoSort).disabled(model.root == nil)
                Toggle("Only unclear names", isOn: $model.settings.naming.onlyUnclear)
                Toggle("Date first", isOn: $model.settings.naming.dateAtStart)
                Spacer()
            }
            .toggleStyle(.checkbox)
            .fixedSize(horizontal: false, vertical: true)
            if model.autoSort && !model.extraSources.isEmpty {
                HStack(spacing: 18) {
                    Text("Also watch:").foregroundStyle(.secondary)
                    ForEach(model.extraSources) { source in
                        Toggle(source.name, isOn: Binding(
                            get: { model.enabledSources.contains(source.id) },
                            set: { on in
                                if on { model.enabledSources.insert(source.id) } else { model.enabledSources.remove(source.id) }
                            }))
                    }
                    Spacer()
                }
                .toggleStyle(.checkbox)
            }
            ForEach(model.cards, id: \.self) { card in
                HStack {
                    Image(systemName: "camera")
                    Text("\(card.lastPathComponent) is connected")
                    Button("Import photos and videos") { model.importFromCamera(card) }
                    Spacer()
                }
            }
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
            Toggle("Include in sort", isOn: $item.isSelected).labelsHidden().disabled(item.skipReason != nil)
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
                Label(item.folderPath.isEmpty ? String(localized: "Stays here") : item.folderPath, systemImage: "folder")
                    .font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                Button { showWhy.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Why this name?")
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

struct SearchView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search by meaning: “flight to Tokyo”, “pdf bills last month”", text: $model.query)
                    .textFieldStyle(.plain).font(.title3)
                    .onSubmit { model.runSearch() }
                    .onChange(of: model.query) { model.runSearch() }
                Button("Ask") { model.ask() }.disabled(model.query.isEmpty || model.asking)
            }
            .padding()
            Divider()
            if model.index.indexing {
                ProgressView("Reading your files").padding(8)
            }
            if model.asking { ProgressView().padding() }
            if let answer = model.askAnswer {
                VStack(alignment: .leading, spacing: 6) {
                    Text(answer.answer).font(.body)
                    ForEach(answer.sources.prefix(3)) { doc in
                        Button(doc.name) { model.reveal(doc.path) }.buttonStyle(.link)
                    }
                }
                .padding().frame(maxWidth: .infinity, alignment: .leading).background(.thinMaterial)
            }
            if model.hits.isEmpty {
                ContentUnavailableView(model.query.isEmpty ? String(localized: "Search your files") : String(localized: "No matches"), systemImage: "magnifyingglass",
                                       description: Text(model.root == nil ? String(localized: "Choose a folder on the Sort page first.") : String(localized: "\(model.index.docs.count) files indexed.")))
            } else {
                List(model.hits) { hit in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.doc.name).font(.body.weight(.medium))
                            Text(URL(fileURLWithPath: hit.doc.path).deletingLastPathComponent().path)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        }
                        Spacer()
                        Button("Show in Finder") { model.reveal(hit.doc.path) }
                    }
                }
            }
        }
    }
}

struct CleanupView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Clean Up").font(.title2.bold())
                    Text("Files are moved to “Old files”, never deleted.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Scan") { model.scanCleanup() }.disabled(model.root == nil)
                Button("Move \(model.cleanup.filter(\.isSelected).count) aside") { model.archiveCleanup() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.cleanup.filter(\.isSelected).isEmpty)
            }
            .padding()
            Divider()
            if model.photosScanned && !model.photoGroups.isEmpty {
                HStack {
                    Image(systemName: "photo.stack")
                    Text("\(model.photoGroups.count) groups of near-identical photos. The best of each is kept.")
                    Spacer()
                    Button("Move the rest aside") { model.archiveNearDuplicates() }
                }
                .padding(.horizontal).padding(.vertical, 8).background(.thinMaterial)
            }
            if !model.cleanupScanned {
                ContentUnavailableView("Make room to breathe", systemImage: "sparkles", description: Text("Scan for installed installers, old screenshots, large and untouched files."))
            } else if model.cleanup.isEmpty {
                ContentUnavailableView("Nothing to clear", systemImage: "checkmark.seal")
            } else {
                List {
                    ForEach(CleanupKind.allCases, id: \.self) { kind in
                        let group = model.cleanup.indices.filter { model.cleanup[$0].kind == kind }
                        if !group.isEmpty {
                            SwiftUI.Section(LocalizedStringKey(kind.rawValue)) {
                                ForEach(group, id: \.self) { index in
                                    HStack {
                                        Toggle("Move aside", isOn: $model.cleanup[index].isSelected).labelsHidden()
                                        VStack(alignment: .leading) {
                                            Text(model.cleanup[index].url.lastPathComponent)
                                            Text(model.cleanup[index].reason).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(ByteCountFormatter.string(fromByteCount: model.cleanup[index].size, countStyle: .file)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if let banner = model.banner {
                Divider()
                Text(banner).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.thinMaterial)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct RulesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Rules in plain words").font(.title2.bold())
                Picker("Financial year starts in", selection: $model.settings.fiscalStartMonth) {
                    ForEach(1...12, id: \.self) { month in
                        Text(month == 1 ? String(localized: "January (calendar year)") : Calendar.current.monthSymbols[month - 1]).tag(month)
                    }
                }
                .frame(width: 340)
                HStack {
                    TextField("Bank statements go in Finance, by year.", text: $model.ruleDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.addRule() }
                    Button("Add rule") { model.addRule() }.buttonStyle(.borderedProminent).disabled(model.ruleDraft.isEmpty)
                }
                if let draft = model.draftRule {
                    Label("Understood: \(describe(draft))", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
                } else if let error = model.ruleError, !model.ruleDraft.isEmpty {
                    Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                }
            }
            .padding()
            Divider()
            List {
                SwiftUI.Section("Your rules") {
                    if model.settings.rules.isEmpty { Text("None yet.").foregroundStyle(.secondary) }
                    ForEach($model.settings.rules) { $rule in
                        HStack {
                            Toggle("Rule enabled", isOn: $rule.enabled).labelsHidden()
                            VStack(alignment: .leading) {
                                Text(rule.text)
                                Text(describe(rule)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) { model.removeRule(rule.id) } label: { Image(systemName: "trash") }.buttonStyle(.plain).accessibilityLabel("Delete rule")
                        }
                    }
                }
                SwiftUI.Section("Learned from your moves") {
                    if model.settings.learned.isEmpty { Text("Move a sorted file somewhere else and it will remember.").foregroundStyle(.secondary) }
                    ForEach(model.settings.learned) { learned in
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(learned.paper == .unknown ? learned.kind.rawValue : learned.paper.label) → \(learned.folder)")
                                Text("From moving \(learned.example)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Forget") { model.forget(learned.id) }
                        }
                    }
                }
            }
        }
    }

    func describe(_ rule: SortRule) -> String {
        var what = rule.match.papers.map { $0.label.lowercased() } + rule.match.kinds.map(\.rawValue)
        what += rule.match.keywords.map { "“\($0)”" } + rule.match.senders.map { "from \($0)" }
        return "\(what.joined(separator: ", ")) → \(rule.folder)\(rule.byYear ? " / year" : "")"
    }
}
