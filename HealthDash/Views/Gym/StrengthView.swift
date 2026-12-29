import Charts
import SwiftData
import SwiftUI

struct StrengthView: View {
    @Query(sort: \GymSession.start, order: .reverse) private var sessions: [GymSession]
    @State private var span = Span.sixMonths
    @State private var muscle: Muscle?
    @State private var exercise: String?
    @State private var editing: GymSession?

    enum Span: Int, CaseIterable, Identifiable {
        case threeMonths = 3, sixMonths = 6, year = 12
        var id: Int { rawValue }
        var label: String { self == .year ? "Y" : "\(rawValue)M" }
        var start: Date { Calendar.current.date(byAdding: .month, value: -rawValue, to: .now) ?? .now }
    }

    var body: some View {
        let log = sessions.flatMap(\.logged)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    bodyCard(log)
                    if log.isEmpty {
                        Card(title: "Nothing logged yet", systemImage: "dumbbell.fill", tint: Theme.strength) {
                            EmptyState(text: "Start a gym session in Workouts, or add details to a strength workout. Sets count once you tap Finish.", systemImage: "dumbbell")
                        }
                        if sessions.contains(where: \.isFinished) { sessionsCard }
                    } else {
                        insightsCard(StrengthInsights.make(log)) { name in
                            withAnimation { exercise = name; proxy.scrollTo("story", anchor: .top) }
                        }
                        storyCard(log).id("story")
                        volumeCard(log)
                        recordsCard(GymMath.records(in: log))
                        sessionsCard
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 28)
            }
        }
        .background(PageBackground(tint: Theme.strength))
        .navigationTitle("Strength")
        .sheet(item: $editing) { GymEditor(session: $0) }
    }

    // MARK: Body map

    private func bodyCard(_ log: [LoggedExercise]) -> some View {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        let sets = GymMath.muscleSets(log, from: weekAgo, to: .now)
        let week = log.filter { $0.date >= weekAgo }
        return Card(title: "Muscles trained", subtitle: "Last 7 days", systemImage: "figure.arms.open", tint: Theme.strength) {
            BodyMap(sets: sets, selected: $muscle).frame(maxHeight: 330)
            BodyMapLegend()
            Divider()
            if let muscle {
                let names = week.filter { $0.primary == muscle || $0.secondary.contains(muscle) }.map(\.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(muscle.name): \(Fmt.number(sets[muscle] ?? 0, digits: (sets[muscle] ?? 0).truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1)) sets")
                        .font(.subheadline.weight(.semibold))
                    Text(names.isEmpty ? "Not trained in the last 7 days." : Set(names).sorted().joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Tap a muscle for details. A set counts fully for the main muscle and half for helpers.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Insights

    @ViewBuilder
    private func insightsCard(_ insights: [StrengthInsight], open: @escaping (String) -> Void) -> some View {
        if !insights.isEmpty {
            Card(title: "Worth knowing", systemImage: "sparkles", tint: Theme.record) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(insights) { insight in
                        Button { if let name = insight.exercise { open(name) } } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: icon(insight.kind)).font(.body.weight(.semibold))
                                    .foregroundStyle(insight.kind == .progress ? Theme.workouts : .orange).frame(width: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(insight.title).font(.subheadline.weight(.semibold))
                                    Text(insight.detail).font(.caption).foregroundStyle(.secondary)
                                    Text(insight.suggestion).font(.caption.weight(.medium))
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func icon(_ kind: StrengthInsight.Kind) -> String {
        switch kind {
        case .progress: "arrow.up.right.circle.fill"
        case .plateau: "equal.circle.fill"
        case .neglected: "exclamationmark.circle.fill"
        }
    }

    // MARK: Strength story

    private func storyCard(_ log: [LoggedExercise]) -> some View {
        let counts = Dictionary(grouping: log, by: \.name).mapValues { Set($0.map(\.sessionID)).count }
        let names = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        let name = exercise.flatMap { counts[$0] == nil ? nil : $0 } ?? names.first ?? ""
        let all = GymMath.progress(name, in: log)
        let shown = all.points.filter { $0.date >= span.start }
        return Card(title: "Strength story", systemImage: "chart.line.uptrend.xyaxis", tint: Theme.strength) {
            Menu {
                Picker("Exercise", selection: Binding(get: { name }, set: { exercise = $0 })) {
                    ForEach(names, id: \.self) { Text($0).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(name).font(.title3.weight(.bold))
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
                .foregroundStyle(.primary)
            }
            Picker("Range", selection: $span) { ForEach(Span.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
            if shown.isEmpty {
                EmptyState(text: "No \(name.lowercased()) sets in this range.")
            } else {
                StrengthChart(progress: all, points: shown).id(name)
            }
            Text(all.metric == .oneRepMax
                 ? "Estimated one-rep max from your best set of 1–12 reps (Epley formula). It's an estimate, not a tested lift."
                 : "Most reps in one set.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .animation(.snappy, value: span)
        .animation(.snappy, value: exercise)
    }

    // MARK: Volume, records, sessions

    private func volumeCard(_ log: [LoggedExercise]) -> some View {
        let first = max(span.start, log.map(\.date).min() ?? span.start)
        let weeks = GymMath.weeklyVolume(log.filter { $0.date >= first }, from: first, to: .now)
        return Card(title: "Weekly volume", subtitle: "Weight × reps", systemImage: "chart.bar.fill", tint: Theme.strength) {
            VolumeChart(weeks: weeks)
        }
    }

    private func recordsCard(_ records: [PersonalRecord]) -> some View {
        Card(title: "Heaviest sets", subtitle: "Newest first", systemImage: "trophy.fill", tint: Theme.record) {
            VStack(spacing: 12) {
                ForEach(records.prefix(8)) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.subheadline.weight(.semibold))
                            Text(r.date.formatted(.dateTime.day().month(.abbreviated).year())).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(GymMath.setText(r.set)).font(.wide(.headline).monospacedDigit())
                    }
                }
            }
        }
    }

    private var sessionsCard: some View {
        let finished = sessions.filter(\.isFinished)
        return Card(title: "Sessions", subtitle: "\(finished.count)", systemImage: "list.bullet", tint: Theme.strength) {
            LazyVStack(spacing: 0) {
                ForEach(finished) { s in
                    Button { editing = s } label: { GymSessionRow(session: s) }.buttonStyle(.plain)
                }
            }
        }
    }
}

private struct StrengthChart: View {
    let progress: ExerciseProgress
    let points: [ProgressPoint]
    @State private var picked: Date?

    private var selected: ProgressPoint? {
        guard let picked else { return nil }
        return points.min { abs($0.date.timeIntervalSince(picked)) < abs($1.date.timeIntervalSince(picked)) }
    }
    private var digits: Int { progress.metric == .oneRepMax ? 1 : 0 }
    private var domain: ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max(2, (high - low) * 0.2)
        return max(0, low - pad)...(high + pad)
    }

    var body: some View {
        let focus = selected ?? points.last
        VStack(alignment: .leading, spacing: 10) {
            if let focus {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.number(focus.value, digits: digits))
                        .font(.wide(.largeTitle, .bold)).contentTransition(.numericText())
                    Text(progress.unit).foregroundStyle(.secondary)
                    Spacer()
                    if focus.isRecord { Label("Record", systemImage: "trophy.fill").foregroundStyle(Theme.record) }
                    Text(focus.date.formatted(.dateTime.day().month(.abbreviated))).foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(.medium))
            }
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("Date", p.date), yStart: .value("Base", domain.lowerBound), yEnd: .value("Value", p.value))
                        .foregroundStyle(LinearGradient(colors: [Theme.strength.opacity(0.35), Theme.strength.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                        .foregroundStyle(Theme.strength)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                ForEach(points.filter { $0.isRecord || points.count == 1 }) { p in
                    PointMark(x: .value("Date", p.date), y: .value("Value", p.value))
                        .foregroundStyle(Theme.record)
                        .symbolSize(48)
                        .accessibilityLabel("Record, \(p.date.formatted(date: .abbreviated, time: .omitted))")
                }
                if let selected {
                    RuleMark(x: .value("Date", selected.date)).foregroundStyle(.secondary.opacity(0.5))
                    PointMark(x: .value("Date", selected.date), y: .value("Value", selected.value))
                        .foregroundStyle(Theme.strength).symbolSize(110)
                }
            }
            .chartYScale(domain: domain)
            .chartXSelection(value: $picked)
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
            .frame(height: 210)
            .sensoryFeedback(.selection, trigger: selected?.date)
            Label("Gold dots are new records", systemImage: "circle.fill")
                .font(.caption2).foregroundStyle(Theme.record)
        }
    }
}

private struct VolumeChart: View {
    let weeks: [WeekVolume]
    @State private var picked: Date?

    var body: some View {
        let selected = picked.flatMap { d in weeks.last { $0.week <= d } }
        let average = Summaries.average(weeks.dropLast().map(\.volume))   // this week isn't over yet
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let selected {
                    Text("Week of \(selected.week.formatted(.dateTime.day().month(.abbreviated))): **\(Fmt.number(selected.volume)) kg**, \(selected.sets) sets")
                } else if let average {
                    Text("You average **\(Fmt.number(average)) kg** a week")
                } else {
                    Text("**\(Fmt.number(weeks.last?.volume ?? 0)) kg** this week")
                }
            }
            .font(.subheadline)
            Chart {
                ForEach(weeks) { w in
                    BarMark(x: .value("Week", w.week, unit: .weekOfYear), y: .value("Volume", w.volume))
                        .foregroundStyle(Theme.strength)
                        .opacity(selected == nil || selected == w ? 1 : 0.35)
                        .cornerRadius(1)
                }
                if let average {
                    RuleMark(y: .value("Average", average)).foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartXSelection(value: $picked)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let d = v.as(Double.self) { Text(Fmt.compact(d)) } }
                }
            }
            .frame(height: 170)
        }
    }
}
