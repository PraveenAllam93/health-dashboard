import Charts
import SwiftData
import SwiftUI

struct FoodThumb: View {
    let entry: FoodEntry
    var size: CGFloat = 48
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: entry.meal.symbol).foregroundStyle(Theme.food).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.food.opacity(0.15)) }
        }
        .frame(width: size, height: size)
        .clipShape(Rectangle())
        .accessibilityHidden(true)
        .task(id: entry.photoID) {
            guard let id = entry.photoID else { image = nil; return }
            let side = size * 3
            image = await Task.detached {
                PhotoStore.shared.load(id).flatMap(UIImage.init)?.preparingThumbnail(of: CGSize(width: side, height: side))
            }.value
        }
    }
}

struct FoodRow: View {
    let entry: FoodEntry

    var body: some View {
        HStack(spacing: 12) {
            FoodThumb(entry: entry)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("\(entry.meal.name) · \(Fmt.clock(entry.date))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.kcal > 0 ? "\(Fmt.number(entry.kcal)) kcal" : "–").font(.subheadline.weight(.semibold).monospacedDigit())
                if entry.estimatedBy != nil { Label("Estimate", systemImage: "sparkles").font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Protein, carbs and fat by the calories each one brings.
struct MacroBar: View {
    let day: FoodDay

    var body: some View {
        let parts: [(name: String, grams: Double, kcal: Double, color: Color)] = [
            ("Protein", day.protein, day.protein * 4, Theme.strength),
            ("Carbs", day.carbs, day.carbs * 4, Theme.steps),
            ("Fat", day.fat, day.fat * 9, Theme.hrv)
        ]
        let total = parts.reduce(0) { $0 + $1.kcal }
        VStack(spacing: 10) {
            if total > 0 { PixelShare(parts: parts.map { ($0.kcal, $0.color) }, rows: 2) }
            HStack {
                ForEach(parts, id: \.name) { p in
                    HStack(spacing: 5) {
                        Circle().fill(p.color).frame(width: 8, height: 8)
                        Text(p.name).foregroundStyle(.secondary)
                        Text("\(Fmt.number(p.grams)) g").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .font(.caption)
        }
    }
}

/// On the Summary tab.
struct FoodCard: View {
    @Query(sort: \FoodEntry.date, order: .reverse) private var entries: [FoodEntry]
    @State private var adding = false

    var body: some View {
        let today = entries.filter { Calendar.current.isDateInToday($0.date) }
        let day = FoodDay.group(today).values.first ?? FoodDay(date: .now)
        Card(title: "Food", subtitle: "Today", systemImage: "fork.knife", tint: Theme.food) {
            NavigationLink(value: JournalRoute.food) {
                HStack(spacing: 4) {
                    Text(Fmt.number(day.kcal)).font(.wide(.title, .bold)).contentTransition(.numericText())
                    Text("kcal").foregroundStyle(.secondary)
                    Spacer()
                    ForEach(today.prefix(3)) { FoodThumb(entry: $0, size: 36) }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if day.count > 0 { MacroBar(day: day) }
            Button { adding = true } label: { Label("Add food", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Theme.food)
        }
        .sheet(isPresented: $adding) { FoodEditor() }
    }
}

struct FoodView: View {
    @Query(sort: \FoodEntry.date, order: .reverse) private var entries: [FoodEntry]
    @State private var adding = false
    @State private var editing: FoodEntry?
    @State private var picked: Date?

    var body: some View {
        let calendar = Calendar.current
        let days = FoodDay.group(entries)
        let today = calendar.startOfDay(for: .now)
        let fortnight = (0..<14).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { days[$0] ?? FoodDay(date: $0) }
        ScrollView {
            LazyVStack(spacing: 16) {
                Card(title: "Today", systemImage: "fork.knife", tint: Theme.food) {
                    let day = days[today] ?? FoodDay(date: today)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Fmt.number(day.kcal)).font(.system(size: 40, weight: .bold).width(.expanded))
                        Text("kcal").foregroundStyle(.secondary)
                    }
                    MacroBar(day: day)
                }
                if entries.isEmpty {
                    Card(title: "No meals yet", systemImage: "camera.fill", tint: Theme.food) {
                        EmptyState(text: "Add a meal with a photo or just type it in.", systemImage: "fork.knife")
                    }
                } else {
                    trend(fortnight)
                    ForEach(days.keys.sorted(by: >).prefix(60), id: \.self) { day in
                        Card(title: day == today ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)),
                             subtitle: "\(Fmt.number(days[day]?.kcal ?? 0)) kcal", systemImage: "calendar", tint: Theme.food) {
                            ForEach(entries.filter { calendar.isDate($0.date, inSameDayAs: day) }) { e in
                                Button { editing = e } label: { FoodRow(entry: e) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 28)
        }
        .background(PageBackground(tint: Theme.food))
        .navigationTitle("Food")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add food", systemImage: "plus") { adding = true } } }
        .sheet(isPresented: $adding) { FoodEditor() }
        .sheet(item: $editing) { FoodEditor(entry: $0) }
    }

    private func trend(_ days: [FoodDay]) -> some View {
        let full = days.dropLast().filter { $0.count > 0 }   // today isn't over yet
        let selected = picked.flatMap { d in days.last { $0.date <= d } }
        return Card(title: "Last 14 days", systemImage: "chart.bar.fill", tint: Theme.food) {
            Group {
                if let selected {
                    Text("\(selected.date.formatted(.dateTime.day().month(.abbreviated))): **\(selected.count == 0 ? "nothing logged" : "\(Fmt.number(selected.kcal)) kcal")**")
                } else if let average = Summaries.average(full.map(\.kcal)) {
                    Text("**\(Fmt.number(average)) kcal** average over \(full.count) logged day\(full.count == 1 ? "" : "s")")
                } else {
                    Text("Your average appears after the first full day.").foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
            Chart(days) { d in
                BarMark(x: .value("Day", d.date, unit: .day), y: .value("kcal", d.kcal))
                    .foregroundStyle(Theme.food)
                    .opacity(selected == nil || selected == d ? 1 : 0.35)
                    .cornerRadius(1)
            }
            .chartXSelection(value: $picked)
            .frame(height: 170)
        }
    }
}
