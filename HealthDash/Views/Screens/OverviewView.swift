import SwiftUI
import Charts

struct OverviewView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        DashboardPage(title: "Summary", tint: Theme.move, showsRangePicker: false, fixedRanges: [.day, .week]) {
            let today = store.snapshot(.day)
            let week = store.snapshot(.week)
            let calendar = Calendar.current

            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            RingsCard(day: today.activity.last ?? week.activity.last(where: { calendar.isDateInToday($0.date) }))

            TileGrid {
                StatTile(title: "Steps", value: Fmt.number(sum(today.steps)), systemImage: "figure.walk",
                         tint: Theme.steps, footnote: "Last 7 days", spark: week.steps)
                StatTile(title: "Distance", value: Fmt.number(sum(today.distance), digits: 1), unit: "km",
                         systemImage: "map.fill", tint: Theme.distance, footnote: "Last 7 days", spark: week.distance)
                StatTile(title: "Exercise", value: Fmt.number(sum(today.exerciseMinutes)), unit: "min",
                         systemImage: "figure.run", tint: Theme.exercise, footnote: "Last 7 days", spark: week.exerciseMinutes)
                StatTile(title: "Active energy", value: Fmt.number(sum(today.activeEnergy)), unit: "kcal",
                         systemImage: "flame.fill", tint: Theme.energy, footnote: "Last 7 days", spark: week.activeEnergy)
            }

            Card(title: "Steps today", subtitle: "by hour", systemImage: "chart.bar.fill", tint: Theme.steps) {
                MetricBarChart(points: today.steps, range: .day, interval: today.interval, tint: Theme.steps,
                               unit: "steps", showAverage: false, height: 150)
            }

            TileGrid {
                StatTile(title: "Resting HR", value: latest(week.restingHeartRate), unit: "bpm",
                         systemImage: "heart.fill", tint: Theme.heart, footnote: "Latest")
                StatTile(title: "HRV", value: latest(week.hrv), unit: "ms",
                         systemImage: "waveform.path.ecg", tint: Theme.hrv, footnote: "Latest")
                StatTile(title: "Last night", value: week.sleep.last.map { Fmt.duration($0.asleep) } ?? "–",
                         systemImage: "bed.double.fill", tint: Theme.sleep,
                         footnote: week.sleep.last.map { "\(Fmt.clock($0.bedtime)) – \(Fmt.clock($0.wakeTime))" } ?? "No sleep data")
                StatTile(title: "Cardio fitness", value: latest(week.vo2Max, digits: 1), unit: "VO₂ max",
                         systemImage: "lungs.fill", tint: Theme.vo2,
                         footnote: week.vo2Max.last.map { $0.date.formatted(.dateTime.day().month(.abbreviated)) } ?? "No readings")
            }

            if !week.workouts.isEmpty {
                Card(title: "Recent workouts", subtitle: "Last 7 days", systemImage: "figure.mixed.cardio", tint: Theme.workouts) {
                    VStack(spacing: 0) {
                        ForEach(Array(week.workouts.prefix(4))) { w in
                            NavigationLink(value: w) { WorkoutRow(workout: w) }
                                .buttonStyle(.plain)
                            if w.id != week.workouts.prefix(4).last?.id { Divider().padding(.leading, 52) }
                        }
                    }
                }
            }

            let insights = Insights.week(week)
            if !insights.isEmpty {
                Card(title: "This week", systemImage: "sparkles", tint: .yellow) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(insights) { insight in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: insight.systemImage)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(insight.tint)
                                    .frame(width: 26)
                                Text(insight.text)
                                    .font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func sum(_ points: [ChartPoint]) -> Double {
        points.reduce(0) { $0 + $1.value }
    }

    private func latest(_ points: [ChartPoint], digits: Int = 0) -> String {
        points.last.map { Fmt.number($0.value, digits: digits) } ?? "–"
    }
}

struct Insight: Identifiable {
    let id = UUID()
    let systemImage: String
    let tint: Color
    let text: String
}

enum Insights {
    static func week(_ s: HealthSnapshot) -> [Insight] {
        var out: [Insight] = []
        let dayName = Date.FormatStyle.dateTime.weekday(.wide)

        if let best = s.steps.max(by: { $0.value < $1.value }), best.value > 0 {
            let avg = Summaries.cumulative(s.steps, range: .week).primary
            out.append(Insight(systemImage: "figure.walk", tint: Theme.steps,
                               text: "Your busiest day was \(best.date.formatted(dayName)) with \(Fmt.number(best.value)) steps. You averaged \(Fmt.number(avg)) a day."))
        }
        if !s.activity.isEmpty {
            let closed = s.activity.filter(\.closedMove).count
            out.append(Insight(systemImage: "circle.circle", tint: Theme.move,
                               text: "You closed your Move ring on \(closed) of \(s.activity.count) days."))
        }
        if !s.sleep.isEmpty {
            let avg = s.sleep.reduce(0) { $0 + $1.asleep } / Double(s.sleep.count)
            out.append(Insight(systemImage: "bed.double.fill", tint: Theme.sleep,
                               text: "You slept \(Fmt.duration(avg)) a night on average over \(s.sleep.count) nights."))
        }
        if !s.workouts.isEmpty {
            let total = s.workouts.reduce(0) { $0 + $1.duration }
            let top = WorkoutTypeStat.group(s.workouts).first
            var text = "\(s.workouts.count) workout\(s.workouts.count == 1 ? "" : "s"), \(Fmt.duration(total)) in total."
            if let top { text += " Most time on \(top.type.name.lowercased())." }
            out.append(Insight(systemImage: "figure.mixed.cardio", tint: Theme.workouts, text: text))
        }
        if s.restingHeartRate.count >= 4 {
            let half = s.restingHeartRate.count / 2
            let first = s.restingHeartRate.prefix(half).map(\.value)
            let last = s.restingHeartRate.suffix(half).map(\.value)
            if let a = Summaries.average(first), let b = Summaries.average(last) {
                let diff = b - a
                let text: String
                if abs(diff) < 1 {
                    text = "Your resting heart rate held steady at about \(Fmt.number(b)) bpm."
                } else {
                    text = "Your resting heart rate was \(Fmt.number(abs(diff))) bpm \(diff < 0 ? "lower" : "higher") in the second half of the week."
                }
                out.append(Insight(systemImage: "heart.fill", tint: Theme.heart, text: text))
            }
        }
        return out
    }
}
