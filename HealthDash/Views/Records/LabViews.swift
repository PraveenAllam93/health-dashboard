import Charts
import SwiftData
import SwiftUI

/// Check every value against the page before anything is saved.
struct LabReview: View {
    let document: HealthDocument
    @Environment(DashboardStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var results: [LabResult]
    @State private var rows: [Row] = []
    @State private var loading = true
    @State private var loaded = false
    @State private var note: String?
    @State private var problem: String?

    struct Row: Identifiable {
        let id = UUID()
        let test: LabTest
        var value: Double
        var unit: String
        var low: Double
        var high: Double
        var doubt: String?
        var picture: UIImage?
        var keep: Bool
    }

    private var saved: [LabResult] { results.filter { $0.documentID == document.id } }
    private var kept: [Row] { rows.filter(\.keep) }
    private var canSave: Bool {
        !loading && (!kept.isEmpty || !saved.isEmpty) && kept.allSatisfy { $0.value > 0 && ($0.low == 0 || $0.high == 0 || $0.low < $0.high) }
    }

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    if loading {
                        HStack(spacing: 12) { ProgressView(); Text("Reading on this iPhone…") }
                    } else {
                        Text(note ?? "Compare each value with the line from your report. Only the ones switched on are saved.")
                            .font(.subheadline)
                    }
                } footer: { Text("Saved with the document's date, \(document.date.formatted(date: .long, time: .omitted)).") }
                ForEach($rows) { $row in LabRowEditor(row: $row) }
                if !loading {
                    Menu {
                        ForEach(LabTest.all.sorted { $0.name < $1.name }) { test in
                            Button(test.name) { rows.append(Row(test: test, value: 0, unit: test.units[0].name, low: 0, high: 0, keep: true)) }
                        }
                    } label: { Label("Add a value yourself", systemImage: "plus") }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Check lab values")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save \(kept.count)", action: save).disabled(!canSave) }
            }
            .alert("Lab values", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
        .interactiveDismissDisabled(!rows.isEmpty)
        .task { await load() }
    }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        defer { loading = false }
        if !saved.isEmpty {
            rows = saved.sorted { $0.name < $1.name }.compactMap { r in
                LabTest.named(r.testID).map { Row(test: $0, value: r.value, unit: r.unit, low: r.low ?? 0, high: r.high ?? 0, keep: true) }
            }
            note = "These are the values saved from this document. Switch one off to delete it."
            return
        }
        let files = store.documentFiles, id = document.fileID
        let result = await Task.detached { () -> Result<[LabReader.Found], Error> in
            Result {
                guard let data = id.flatMap(files.load) else { throw LabReader.Problem.unreadable }
                return try LabReader.read(data)
            }
        }.value
        switch result {
        case .success(let found):
            rows = found.map { f in
                let r = f.reading
                return Row(test: r.test, value: r.value, unit: r.unit, low: r.low ?? 0, high: r.high ?? 0, doubt: r.doubt, picture: f.picture, keep: r.doubt == nil)
            }
            if found.isEmpty { note = "No values the app knows were found. You can add them yourself." }
        case .failure(let error): note = error.localizedDescription
        }
    }

    private func save() {
        saved.forEach(context.delete)
        for r in kept {
            context.insert(LabResult(testID: r.test.id, value: r.value, unit: r.unit, low: r.low > 0 ? r.low : nil, high: r.high > 0 ? r.high : nil,
                                     date: document.date, documentID: document.id))
        }
        do { try context.save(); dismiss() } catch { context.rollback(); problem = error.localizedDescription }
    }
}

private struct LabRowEditor: View {
    @Binding var row: LabReview.Row

    var body: some View {
        Section {
            Toggle(isOn: $row.keep) { Text(row.test.name).fontWeight(.semibold) }
            if let picture = row.picture {
                Image(uiImage: picture).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 60)
                    .background(.white)
                    .accessibilityLabel("The line from your report")
            }
            HStack {
                Text("Result")
                Spacer()
                NumberField(label: "\(row.test.name) result", value: $row.value, allowsDecimal: true, digits: 5).frame(width: 92)
                if row.test.units.count > 1 {
                    Picker("Unit", selection: $row.unit) { ForEach(row.test.units, id: \.name) { Text($0.name).tag($0.name) } }.labelsHidden()
                } else { Text(row.unit).foregroundStyle(.secondary) }
            }
            HStack {
                Text("Lab's range")
                Spacer()
                NumberField(label: "Lowest normal", value: $row.low, allowsDecimal: true, digits: 5).frame(width: 80)
                Text("to").foregroundStyle(.secondary)
                NumberField(label: "Highest normal", value: $row.high, allowsDecimal: true, digits: 5).frame(width: 80)
            }
        } footer: {
            if let doubt = row.doubt { Label(doubt, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.amber) }
            else if row.value > 0, !row.test.isPlausible(row.value, unit: row.unit) {
                Label("This looks too high or too low. Check the decimal point and unit.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.amber)
            }
        }
    }
}

/// Your latest value for each test, with anything outside the lab's range first.
struct LabsCard: View {
    @Query(sort: \LabResult.date, order: .reverse) private var results: [LabResult]
    @State private var opened: LabTest?

    var body: some View {
        var seen = Set<String>()
        let latest = results.filter { seen.insert($0.testID).inserted }
            .sorted { ($0.status.isOutside ? 0 : 1, $0.name) < ($1.status.isOutside ? 0 : 1, $1.name) }
        let outside = latest.filter(\.status.isOutside).count
        if !latest.isEmpty {
            Card(title: "Lab values", subtitle: "Latest of each", systemImage: "testtube.2", tint: Theme.hrv) {
                Text(outside == 0 ? "Nothing outside the ranges saved from your reports" : "\(outside) of \(latest.count) outside the lab's range")
                    .font(.wide(.headline, .bold)).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(latest) { r in
                        Button { opened = LabTest.named(r.testID) } label: { row(r) }.buttonStyle(.plain)
                        if r.id != latest.last?.id { Divider() }
                    }
                }
                Text("Compared with the range printed on your own report. It isn't a diagnosis, so ask your doctor what a value means for you.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .sheet(item: $opened) { LabDetail(test: $0) }
        }
    }

    private func row(_ r: LabResult) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.subheadline.weight(.medium))
                Text(r.status.isOutside ? r.status.text : r.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(r.status.isOutside ? Theme.amber : .secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if let low = r.low, let high = r.high { RangeStrip(value: r.value, low: low, high: high).frame(width: 78) }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(LabText.number(r.value)).font(.wide(.subheadline)).foregroundStyle(r.status.isOutside ? Theme.amber : .primary)
                Text(r.unit).font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: 104, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

enum LabText {
    static func number(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...5))) }
}

/// The middle blocks are the lab's range. The dark block is you.
private struct RangeStrip: View {
    let value: Double, low: Double, high: Double

    var body: some View {
        Canvas { context, size in
            let count = 13, step = size.width / CGFloat(count)
            let place = 0.25 + 0.5 * (value - low) / max(high - low, 0.0001)
            var mine = min(count - 1, max(0, Int(place * Double(count))))
            if value >= low && value <= high { mine = min(9, max(3, mine)) } else if value < low { mine = min(2, mine) } else { mine = max(10, mine) }
            for i in 0..<count {
                let color: Color = i == mine ? .primary : (3...9).contains(i) ? Theme.mint.opacity(0.45) : Theme.amber.opacity(0.18)
                context.fill(Path(CGRect(x: CGFloat(i) * step, y: 0, width: step - 1.5, height: size.height)), with: .color(color))
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

private struct LabDetail: View {
    let test: LabTest
    @Query(sort: \LabResult.date) private var results: [LabResult]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let all = results.filter { $0.testID == test.id }
        let unit = all.last?.unit ?? ""
        let shown = all.filter { $0.unit == unit }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let last = shown.last {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(LabText.number(last.value)).font(.wide(.largeTitle, .bold))
                                Text(unit).foregroundStyle(.secondary)
                            }
                            Text(last.status.text).font(.subheadline.weight(.semibold)).foregroundStyle(last.status.isOutside ? Theme.amber : Theme.mint)
                        }
                    }
                    if shown.count > 1 { chart(shown) } else { Text("Add an older or newer report to see how this changes.").font(.subheadline).foregroundStyle(.secondary) }
                    if shown.count < all.count {
                        Text("Some reports use another unit, so they're listed but not on the chart.").font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(spacing: 0) {
                        ForEach(all.reversed()) { r in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline)
                                    Text(range(r)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(LabText.number(r.value)) \(r.unit)").font(.subheadline.weight(.semibold))
                                    .foregroundStyle(r.status.isOutside ? Theme.amber : .primary)
                            }
                            .padding(.vertical, 10)
                            Divider()
                        }
                    }
                    Text("To correct a value, open its document and tap Edit lab values.").font(.caption).foregroundStyle(.secondary)
                }
                .padding()
            }
            .background(PageBackground(tint: Theme.hrv))
            .navigationTitle(test.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func range(_ r: LabResult) -> String {
        switch (r.low, r.high) {
        case let (low?, high?): "Lab's range \(LabText.number(low)) to \(LabText.number(high))"
        case let (nil, high?): "Lab's range up to \(LabText.number(high))"
        case let (low?, nil): "Lab's range from \(LabText.number(low))"
        default: "No range saved"
        }
    }

    private func chart(_ shown: [LabResult]) -> some View {
        let numbers = shown.flatMap { [$0.value, $0.low, $0.high].compactMap { $0 } }
        let low = numbers.min() ?? 0, high = numbers.max() ?? 1, pad = max((high - low) * 0.15, high * 0.02)
        let bottom = max(0, low - pad), top = high + pad
        return Chart {
            ForEach(shown) { r in
                if r.low != nil || r.high != nil {
                    AreaMark(x: .value("Date", r.date), yStart: .value("Low", r.low ?? bottom), yEnd: .value("High", r.high ?? top))
                        .foregroundStyle(Theme.mint.opacity(0.16))
                }
            }
            ForEach(shown) { r in
                LineMark(x: .value("Date", r.date), y: .value(test.name, r.value))
                    .foregroundStyle(Theme.hrv).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            ForEach(shown) { r in
                PointMark(x: .value("Date", r.date), y: .value(test.name, r.value))
                    .symbol(.square).symbolSize(60).foregroundStyle(r.status.isOutside ? Theme.amber : Theme.hrv)
            }
        }
        .chartYScale(domain: bottom...top)
        .frame(height: 210)
        .accessibilityLabel("\(test.name) over time")
    }
}
