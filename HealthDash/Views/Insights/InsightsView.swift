import Charts
import SwiftUI

struct InsightsView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let a = store.analysis {
                    if let r = a.readiness { ReadinessDetail(readiness: r) }
                    discoveries(a)
                    TimelineCard(days: a.days)
                    if !a.load.points.isEmpty { LoadCard(load: a.load) }
                    HeatmapCard(days: a.days)
                } else {
                    ProgressView("Reading your last 12 months").frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 28)
        }
        .background(PageBackground(tint: Theme.distance))
        .navigationTitle("Insights")
        .modifier(LoadsAnalysis())
    }

    private func discoveries(_ a: Analysis) -> some View {
        Card(title: "Patterns in your data", systemImage: "point.3.connected.trianglepath.dotted", tint: Theme.hrv) {
            if a.discoveries.isEmpty {
                EmptyState(text: "No pattern is strong enough to show yet. Each needs at least 10 days of both kinds.", systemImage: "circle.dotted")
            }
            ForEach(a.discoveries) { d in
                DiscoveryCard(discovery: d)
                Divider()
            }
            Text("Checked \(a.checked) possible patterns and kept \(a.discoveries.count). Taller blocks mean more days, the line is the average, and each day is adjusted for the weeks around it. A pattern isn't proof that one thing causes the other.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Exactly what moved the score.
private struct ReadinessDetail: View {
    let readiness: Readiness

    var body: some View {
        Card(title: "Today for you", systemImage: "gauge.with.needle", tint: Theme.distance) {
            ReadinessHeader(readiness: readiness)
            ForEach(readiness.parts) { part in
                VStack(spacing: 5) {
                    HStack {
                        Text(part.metric == .effort ? "Effort, last 2 days" : part.metric.name)
                        Spacer()
                        Text(part.metric.text(part.today)).fontWeight(.semibold)
                        Text("usually \(part.metric.text(part.normal))").foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    GeometryReader { geo in
                        let half = geo.size.width / 2
                        ZStack(alignment: .leading) {
                            Rectangle().fill(.quaternary)
                            Rectangle().fill(part.push >= 0 ? Theme.workouts : Theme.steps)
                                .frame(width: max(3, half * abs(part.push)))
                                .offset(x: part.push >= 0 ? half : half - max(3, half * abs(part.push)))
                            Rectangle().fill(.primary).frame(width: 1.5, height: 12).offset(x: half)
                        }
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                }
            }
            Text("50 is your own normal over the last 60 days. Bars to the right help, bars to the left hold you back. It's a guide, not a medical score.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Sleep, training and heart on one time axis. Drag to read a whole day at once.
private struct TimelineCard: View {
    let days: [DayRecord]
    @State private var picked: Date?

    private static let lanes: [Metric] = [.sleep, .effort, .hrv, .resting]

    var body: some View {
        let shown = Array(days.suffix(57).dropLast())
        let day = picked.flatMap { p in shown.last { $0.date <= p } }
        Card(title: "Everything together", subtitle: "Last 8 weeks", systemImage: "square.stack.3d.up", tint: Theme.distance) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.map { $0.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) } ?? "Drag across to explore a day")
                    .font(.subheadline.weight(.semibold))
                Text(day.map(summary) ?? "Sleep bars show how far each night was from your usual. Dots mark unusual days.").font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            ForEach(Self.lanes) { lane($0, shown, day) }
        }
        .sensoryFeedback(.selection, trigger: day?.date)
    }

    private func summary(_ d: DayRecord) -> String {
        let training = d.sessions.map { "\($0.type) \(Fmt.duration($0.minutes * 60))" }
        let values = [Metric.sleep, .hrv, .resting].compactMap { m in m.value(d).map { "\(m.name) \(m.text($0))" } }
        return ((training.isEmpty ? ["Rest day"] : training) + values).joined(separator: " · ")
    }

    private func lane(_ metric: Metric, _ shown: [DayRecord], _ day: DayRecord?) -> some View {
        let points = shown.compactMap { d in metric.value(d).map { ChartPoint(date: d.date, value: $0) } }
        let values = points.map(\.value)
        let mean = Stats.mean(values) ?? 0, sd = Stats.deviation(values) ?? 0
        let isBar = metric == .sleep || metric == .effort
        let base = metric == .sleep ? mean : 0
        let low = metric == .effort ? 0 : (values.min() ?? 0) - (metric == .sleep ? 0.2 : 2), high = max((values.max() ?? 1) * (isBar ? 1.05 : 1) + (isBar ? 0 : 2), low + 1)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(metric.name).font(.caption.weight(.semibold)).foregroundStyle(metric.tint)
                Spacer()
                Text(day.flatMap(metric.value).map(metric.text) ?? "usually \(metric.text(mean))").font(.caption).foregroundStyle(.secondary)
            }
            if points.count < 5 {
                Text("Not enough data").font(.caption).foregroundStyle(.tertiary).frame(height: 30)
            } else {
                Chart {
                    if !isBar {
                        RectangleMark(yStart: .value("Low", max(low, mean - sd)), yEnd: .value("High", min(high, mean + sd)))
                            .foregroundStyle(metric.tint.opacity(0.10))
                    }
                    ForEach(points) { p in
                        if isBar {
                            BarMark(x: .value("Day", p.date, unit: .day), yStart: .value("Usual", base), yEnd: .value(metric.name, p.value))
                                .foregroundStyle(metric.tint.opacity(day == nil || day?.date == p.date ? 0.85 : 0.35))
                                .cornerRadius(1)
                        } else {
                            LineMark(x: .value("Day", p.date, unit: .day), y: .value(metric.name, p.value))
                                .foregroundStyle(metric.tint).lineStyle(StrokeStyle(lineWidth: 1.5)).interpolationMethod(.monotone)
                            if abs(p.value - mean) > sd * 1.5 {
                                PointMark(x: .value("Day", p.date, unit: .day), y: .value(metric.name, p.value))
                                    .foregroundStyle(metric.tint).symbolSize(26)
                            }
                        }
                    }
                    if let day {
                        RuleMark(x: .value("Day", day.date, unit: .day)).foregroundStyle(.secondary.opacity(0.5))
                    }
                }
                .chartXScale(domain: (shown.first?.date ?? .now)...(days.last?.date ?? .now))
                .chartYScale(domain: low...high)
                .chartYAxis(.hidden)
                .chartXAxis {
                    if metric == Self.lanes.last {
                        AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
                    }
                }
                .chartXSelection(value: $picked)
                .frame(height: metric == Self.lanes.last ? 72 : 52)
            }
        }
    }
}

private struct LoadCard: View {
    let load: TrainingLoad

    var body: some View {
        Card(title: "Training load", subtitle: "Last 12 weeks", systemImage: "chart.xyaxis.line", tint: Theme.workouts) {
            Text(headline).font(.wide(.headline, .bold))
            Chart {
                ForEach(load.points) { p in
                    AreaMark(x: .value("Day", p.date), yStart: .value("Low", p.usual * 0.8), yEnd: .value("High", p.usual * 1.3), series: .value("Series", "Usual"))
                        .foregroundStyle(Color.secondary.opacity(0.15)).interpolationMethod(.monotone)
                    LineMark(x: .value("Day", p.date), y: .value("Last 7 days", p.week), series: .value("Series", "Week"))
                        .foregroundStyle(Theme.workouts).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 160)
            Text("The line is your last 7 days of effort: minutes, weighted by heart rate. The band is around your 4-week average.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var headline: String {
        guard let r = load.ratio else { return "No training in the last 4 weeks" }
        let percent = Fmt.number(abs(r - 1) * 100)
        if r > 1.3 { return "Ramping up fast: \(percent)% above your 4-week average" }
        if r < 0.8 { return "Easing off: \(percent)% below your 4-week average" }
        return "Steady, in line with your last 4 weeks"
    }
}

private struct HeatmapCard: View {
    let days: [DayRecord]
    @State private var metric = Metric.effort
    @State private var picked: DayRecord?

    private let cell: CGFloat = 14, gap: CGFloat = 3

    var body: some View {
        let calendar = Calendar.current
        let values = days.compactMap(metric.value).filter { $0 > 0 }.sorted()
        let lead = days.first.map { (calendar.component(.weekday, from: $0.date) - calendar.firstWeekday + 7) % 7 } ?? 0
        let columns = (days.count + lead + 6) / 7
        Card(title: "Your year", systemImage: "square.grid.3x3.fill", tint: metric.tint) {
            HStack {
                Picker("Metric", selection: $metric) { ForEach(Metric.allCases) { Text($0.name).tag($0) } }
                    .labelsHidden().tint(metric.tint)
                Spacer()
                Text(picked.map { d in "\(d.date.formatted(.dateTime.day().month(.abbreviated))): \(metric.value(d).map(metric.text) ?? "no data")" } ?? "Tap a day")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Canvas { context, _ in
                    for (i, d) in days.enumerated() {
                        let n = i + lead
                        let rect = CGRect(x: CGFloat(n / 7) * (cell + gap), y: 16 + CGFloat(n % 7) * (cell + gap), width: cell, height: cell)
                        let path = Path(rect)
                        context.fill(path, with: .color(color(metric.value(d), values)))
                        if picked?.date == d.date { context.stroke(path, with: .color(.primary), lineWidth: 1.5) }
                        if calendar.component(.day, from: d.date) == 1 {
                            context.draw(Text(d.date.formatted(.dateTime.month(.abbreviated))).font(.caption2).foregroundStyle(.secondary),
                                         at: CGPoint(x: rect.minX, y: 5), anchor: .leading)
                        }
                    }
                }
                .frame(width: CGFloat(columns) * (cell + gap), height: 16 + 7 * (cell + gap))
                .contentShape(Rectangle())
                .onTapGesture { p in
                    let n = Int(p.x / (cell + gap)) * 7 + Int((p.y - 16) / (cell + gap)) - lead
                    picked = p.y >= 16 && days.indices.contains(n) ? days[n] : nil
                }
            }
            .defaultScrollAnchor(.trailing)
            .accessibilityLabel("\(metric.name) for each day of the last year")
            Text("Darker means more, compared with your own days.").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Four equal groups of your own days.
    private func color(_ value: Double?, _ sorted: [Double]) -> Color {
        guard let value, value > 0, !sorted.isEmpty else { return Color(.systemFill).opacity(0.5) }
        let below = sorted.partitioningIndex { $0 >= value }
        return metric.tint.opacity([0.25, 0.45, 0.7, 1][min(3, below * 4 / sorted.count)])
    }
}

private extension Array {
    /// Binary search in a sorted array.
    func partitioningIndex(where matches: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if matches(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}
