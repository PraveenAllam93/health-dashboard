import Charts
import SwiftData
import SwiftUI

/// On the Summary tab.
struct RecordsCard: View {
    @Environment(DashboardStore.self) private var store
    @Query private var entries: [BodyEntry]
    @Query private var documents: [HealthDocument]

    var body: some View {
        let weight = store.bodyPoints(.weight, own: entries).last
        NavigationLink(value: JournalRoute.records) {
            Card(title: "Body and documents", systemImage: "figure.stand", tint: Theme.vo2) {
                HStack(spacing: 4) {
                    if let weight {
                        Text(Fmt.number(weight.value, digits: 1)).font(.wide(.title, .bold))
                        Text("kg").foregroundStyle(.secondary)
                    } else {
                        Text("Add measurements and health documents").font(.subheadline)
                    }
                    Spacer()
                    if !documents.isEmpty {
                        Text("\(documents.count) document\(documents.count == 1 ? "" : "s")").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .task(id: store.refreshToken) { await store.loadBody() }
    }
}

struct RecordsView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BodyCard()
                LabsCard()
                DocumentsCard()
            }
            .padding(.horizontal)
            .padding(.bottom, 28)
        }
        .background(PageBackground(tint: Theme.vo2))
        .navigationTitle("Body and documents")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BodyCard: View {
    @Environment(DashboardStore.self) private var store
    @Query(sort: \BodyEntry.date) private var entries: [BodyEntry]
    @State private var kind = BodyKind.weight
    @State private var adding = false
    @State private var showHistory = false

    var body: some View {
        let all = Dictionary(uniqueKeysWithValues: BodyKind.allCases.map { ($0, store.bodyPoints($0, own: entries)) })
        let used = BodyKind.allCases.filter { !(all[$0] ?? []).isEmpty }
        let shown = used.contains(kind) ? kind : used.first ?? .weight
        let points = all[shown] ?? []
        Card(title: "Body", systemImage: "figure.stand", tint: Theme.vo2) {
            if used.isEmpty {
                EmptyState(text: "Add your weight, waist or any other measurement to start a trend.", systemImage: "ruler")
            } else {
                TileGrid {
                    ForEach(used) { k in
                        if let last = all[k]?.last {
                            StatTile(title: k.name, value: Fmt.number(last.value, digits: 1), unit: k.unit, systemImage: "ruler",
                                     tint: Theme.vo2, footnote: footnote(k, all[k] ?? [], last))
                        }
                    }
                }
                Picker("Measurement", selection: Binding(get: { shown }, set: { kind = $0 })) {
                    ForEach(used) { Text($0.name).tag($0) }
                }
                .labelsHidden().tint(Theme.vo2)
                if let trend = BodyMath.weeklyTrend(points) {
                    Text(sentence(shown, trend)).font(.wide(.headline, .bold)).fixedSize(horizontal: false, vertical: true)
                }
                chart(points, shown)
            }
            Button { adding = true } label: { Label("Add measurements", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Theme.vo2)
            if entries.contains(where: { $0.kind == shown }) {
                Button("Your \(shown.name.lowercased()) entries") { showHistory = true }.font(.subheadline.weight(.semibold))
            }
            if store.canAskForBody {
                Button("Read weight, body fat and waist from Apple Health") { Task { await store.askForBody() } }
                    .font(.subheadline.weight(.semibold))
            }
        }
        .task(id: store.refreshToken) { await store.loadBody() }
        .sheet(isPresented: $adding) { BodyEditor() }
        .sheet(isPresented: $showHistory) { BodyHistory(kind: shown) }
    }

    private func footnote(_ kind: BodyKind, _ points: [BodyPoint], _ last: BodyPoint) -> String {
        guard let c = BodyMath.change(points) else { return last.date.formatted(.dateTime.day().month(.abbreviated)) }
        let sign = c.amount > 0.05 ? "+" : c.amount < -0.05 ? "−" : "±"
        return "\(sign)\(Fmt.number(abs(c.amount), digits: 1)) since \(c.since.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private func sentence(_ kind: BodyKind, _ perWeek: Double) -> String {
        let steady = 0.05
        guard abs(perWeek) >= steady else { return "Steady over the last 8 weeks" }
        let size = perWeek.magnitude.formatted(.number.precision(.fractionLength(0...2)))
        return "\(perWeek > 0 ? "Up" : "Down") about \(size) \(kind.unit) a week over the last 8 weeks"
    }

    private func chart(_ all: [BodyPoint], _ kind: BodyKind) -> some View {
        let yearAgo = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .distantPast
        let recent = all.filter { $0.date >= yearAgo }
        let points = recent.isEmpty ? all : recent
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1, pad = max(1, (high - low) * 0.15)
        return VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(points) { p in
                    PointMark(x: .value("Date", p.date), y: .value(kind.name, p.value))
                        .symbol(.square).symbolSize(22).foregroundStyle(Theme.vo2.opacity(0.35))
                }
                ForEach(BodyMath.smooth(points)) { p in
                    LineMark(x: .value("Date", p.date), y: .value("Average", p.value))
                        .foregroundStyle(Theme.vo2).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
                }
            }
            .chartYScale(domain: (low - pad)...(high + pad))
            .frame(height: 180)
            Text("Squares are readings. The line is a two-week average.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Fill in only what you measured.
private struct BodyEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var values: [BodyKind: Double] = [:]
    @State private var problem: String?

    private var filled: [(kind: BodyKind, value: Double)] {
        BodyKind.allCases.compactMap { k in values[k].flatMap { $0 > 0 ? (k, $0) : nil } }
    }

    var body: some View {
        let odd = filled.first { !$0.kind.allowed.contains($0.value) }
        NavigationStack {
            LookForm {
                Section { DatePicker("Date", selection: $date, in: ...Date.now.addingTimeInterval(60)) }
                Section {
                    ForEach(BodyKind.allCases) { k in
                        HStack {
                            Text(k.name)
                            Spacer()
                            NumberField(label: k.name, value: Binding(get: { values[k] ?? 0 }, set: { values[k] = $0 }), allowsDecimal: true)
                                .frame(width: 84)
                            Text(k.unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                        }
                    }
                } footer: {
                    if let odd {
                        Text("\(odd.kind.name) should be between \(odd.kind.text(odd.kind.allowed.lowerBound)) and \(odd.kind.text(odd.kind.allowed.upperBound)).")
                            .foregroundStyle(.orange)
                    } else {
                        Text("Fill in only what you measured. For a fair trend, measure at the same time of day.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add measurements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(filled.isEmpty || odd != nil) }
            }
            .alert("Body", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
    }

    private func save() {
        for item in filled { context.insert(BodyEntry(item.kind, value: item.value, date: date)) }
        do { try context.save(); dismiss() } catch { context.rollback(); problem = error.localizedDescription }
    }
}

private struct BodyHistory: View {
    let kind: BodyKind
    @Query(sort: \BodyEntry.date, order: .reverse) private var entries: [BodyEntry]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let mine = entries.filter { $0.kind == kind }
        NavigationStack {
            LookForm {
                Section {
                    ForEach(mine) { e in
                        LabeledContent(e.date.formatted(date: .abbreviated, time: .shortened), value: kind.text(e.value))
                    }
                    .onDelete { rows in
                        rows.map { mine[$0] }.forEach(context.delete)
                        try? context.save()
                    }
                } footer: { Text("Swipe left to delete an entry. Readings from Apple Health are changed in the Health app.") }
            }
            .navigationTitle(kind.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
