import SwiftUI
import PetalCore

enum BarItem: Identifiable {
    case nav(Section)
    case file(IndexedDoc)
    case command(String)

    var id: String {
        switch self {
        case .nav(let section): return "nav-\(section.rawValue)"
        case .file(let doc): return "file-\(doc.path)"
        case .command(let text): return "cmd-\(text)"
        }
    }
}

struct CommandBar: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""
    @State private var selected = 0
    @FocusState private var focused: Bool

    var items: [BarItem] {
        var out: [BarItem] = []
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if Commands.looksLikeCommand(trimmed) || Bundles.parseRequest(trimmed) != nil { out.append(.command(trimmed)) }
        let lower = trimmed.lowercased()
        for section in Section.allCases where lower.isEmpty || section.rawValue.lowercased().hasPrefix(lower) || section.localizedName.lowercased().hasPrefix(lower) || "go to \(section.localizedName.lowercased())".hasPrefix(lower) {
            out.append(.nav(section))
        }
        if !trimmed.isEmpty {
            out += model.index.search(trimmed, limit: 8).map { .file($0.doc) }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "command").foregroundStyle(.secondary)
                TextField("Search files, go anywhere, or say “move last month's receipts to Taxes”", text: $text)
                    .textFieldStyle(.plain).font(.title3)
                    .focused($focused)
                    .onSubmit { run() }
                    .onChange(of: text) { selected = 0 }
            }
            .padding(14)
            Divider()
            let current = items
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(current.enumerated()), id: \.element.id) { index, item in
                        row(item, active: index == selected)
                            .contentShape(Rectangle())
                            .onTapGesture { selected = index; run() }
                    }
                }
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 620)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
        .shadow(radius: 24)
        .onAppear { focused = true; if let prefill = model.barPrefill { text = prefill; model.barPrefill = nil } }
        .onKeyPress(.downArrow) { selected = min(selected + 1, max(items.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { selected = max(selected - 1, 0); return .handled }
        .onKeyPress(.escape) { model.showCommandBar = false; return .handled }
    }

    @ViewBuilder
    func row(_ item: BarItem, active: Bool) -> some View {
        HStack {
            switch item {
            case .nav(let section):
                Label("Go to \(section.localizedName)", systemImage: section.icon)
            case .file(let doc):
                VStack(alignment: .leading, spacing: 1) {
                    Label(doc.name, systemImage: "doc")
                    Text(URL(fileURLWithPath: doc.path).deletingLastPathComponent().path)
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
            case .command(let command):
                if Bundles.parseRequest(command) != nil {
                    Label("Run command: \(command)", systemImage: "wand.and.stars")
                } else {
                    Label("Preview command: \(command)", systemImage: "wand.and.stars")
                }
            }
            Spacer()
            if active { Text("↩").foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(active ? Color.accentColor.opacity(0.18) : .clear)
    }

    func run() {
        let current = items
        guard selected < current.count else { return }
        switch current[selected] {
        case .nav(let section):
            model.section = section
            model.showCommandBar = false
        case .file(let doc):
            model.reveal(doc.path)
            model.showCommandBar = false
        case .command(let command):
            model.prepare(command: command)
        }
    }
}

struct CommandPreviewSheet: View {
    @EnvironmentObject var model: AppModel
    @State var plan: CommandPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(plan.summary).font(.headline)
            Text("Nothing moves until you press the button. You can undo the whole batch afterwards.").font(.caption).foregroundStyle(.secondary)
            List {
                ForEach($plan.moves) { $move in
                    HStack {
                        Toggle("Include in move", isOn: $move.isSelected).labelsHidden()
                        VStack(alignment: .leading) {
                            Text(move.from.lastPathComponent)
                            Text(move.from.deletingLastPathComponent().path).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        }
                        Spacer()
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text(plan.destination).font(.caption)
                    }
                }
            }
            .frame(minHeight: 200)
            HStack {
                Spacer()
                Button("Cancel") { model.pendingCommand = nil }.keyboardShortcut(.cancelAction)
                Button("Move \(plan.moves.filter(\.isSelected).count) files") {
                    model.pendingCommand = plan
                    model.confirmCommand()
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(plan.moves.filter(\.isSelected).isEmpty)
            }
        }
        .padding()
        .frame(width: 560, height: 420)
    }
}
