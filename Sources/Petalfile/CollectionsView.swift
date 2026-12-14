import SwiftUI
import PetalCore

struct CollectionsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Collections").font(.title2.bold())
                    Text("Things that belong together, found from what is inside your files.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu("Bundle receipts") {
                    ForEach(periods, id: \.label) { period in
                        Button(period.display) { model.bundleReceipts(label: period.label, range: period.range, includeInvoices: false) }
                    }
                    Divider()
                    Button("Receipts and invoices, this month") {
                        model.bundleReceipts(label: periods[0].label, range: periods[0].range, includeInvoices: true)
                    }
                }
                .disabled(model.root == nil)
            }
            .padding()
            Divider()
            if model.trips.isEmpty && model.studies.isEmpty && model.memories.isEmpty {
                ContentUnavailableView("Nothing grouped yet", systemImage: "rectangle.stack",
                                       description: Text(model.index.indexing ? String(localized: "Reading your files.") : String(localized: "Tickets and bookings become trips, notes on one topic become studies, and days with several photos become memories.")))
            } else {
                List {
                    group("Trips", model.trips, icon: "airplane")
                    group("Studies", model.studies, icon: "book")
                    group("Memories", model.memories, icon: "photo.on.rectangle")
                }
            }
            if let banner = model.banner {
                Divider()
                HStack {
                    Text(banner)
                    Spacer()
                    if let bundle = model.lastBundle { Button("Show zip") { model.reveal(bundle.path); model.lastBundle = nil } }
                }
                .padding(8).background(.thinMaterial)
            }
        }
    }

    var periods: [(label: String, display: String, range: ClosedRange<Date>?)] {
        let cal = Calendar.current
        let now = Date()
        func span(_ c: Calendar.Component, _ offset: Int) -> ClosedRange<Date>? {
            guard let anchor = cal.date(byAdding: c, value: offset, to: now), let i = cal.dateInterval(of: c, for: anchor) else { return nil }
            return i.start...i.end.addingTimeInterval(-1)
        }
        let start = model.settings.fiscalStartMonth
        let fyStartYear = cal.component(.month, from: now) >= start ? cal.component(.year, from: now) : cal.component(.year, from: now) - 1
        let fyLabel = FiscalYear.label(for: now, startMonth: start)
        return [
            ("This month", String(localized: "This month"), span(.month, 0)),
            ("Last month", String(localized: "Last month"), span(.month, -1)),
            ("This year", String(localized: "This year"), span(.year, 0)),
            (start > 1 ? "This financial year (\(fyLabel))" : "Tax year \(fyLabel)",
             start > 1 ? String(localized: "This financial year (\(fyLabel))") : String(localized: "Tax year \(fyLabel)"),
             FiscalYear.range(startYear: fyStartYear, startMonth: start)),
            ("Last financial year", String(localized: "Last financial year"), FiscalYear.range(startYear: fyStartYear - 1, startMonth: start)),
        ]
    }

    @ViewBuilder
    func group(_ title: LocalizedStringKey, _ items: [DocCollection], icon: String) -> some View {
        if !items.isEmpty {
            SwiftUI.Section(title) {
                ForEach(items) { item in
                    HStack {
                        Image(systemName: icon).frame(width: 24).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.body.weight(.medium))
                            Text(subtitle(item)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Gather into a folder") { model.gather(item) }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    func subtitle(_ item: DocCollection) -> String {
        var parts = [String(localized: "\(item.docs.count) files")]
        if let start = item.start, let end = item.end {
            let f = DateFormatter()
            f.dateStyle = .medium
            parts.append(Calendar.current.isDate(start, inSameDayAs: end) ? f.string(from: start) : String(localized: "\(f.string(from: start)) to \(f.string(from: end))"))
        }
        return parts.joined(separator: " · ")
    }
}
