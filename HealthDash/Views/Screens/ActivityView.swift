import SwiftUI

struct ActivityView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        DashboardPage(title: "Activity", tint: Theme.steps) {
            let s = store.snapshot(store.range)
            let r = store.range

            if r == .day {
                RingsCard(day: s.activity.last)
            } else if !s.activity.isEmpty {
                RingsHistoryCard(days: s.activity)
            }

            MetricCard(title: "Steps", systemImage: "figure.walk", tint: Theme.steps,
                       points: s.steps, snapshot: s, unit: "steps")
            MetricCard(title: "Active energy", systemImage: "flame.fill", tint: Theme.energy,
                       points: s.activeEnergy, snapshot: s, unit: "kcal")
            MetricCard(title: "Exercise", systemImage: "figure.run", tint: Theme.exercise,
                       points: s.exerciseMinutes, snapshot: s, unit: "min")
            MetricCard(title: "Walking + running distance", systemImage: "map.fill", tint: Theme.distance,
                       points: s.distance, snapshot: s, unit: "km", digits: 1)
        }
    }
}

/// A card with a headline number and a bar chart for one total, such as steps.
struct MetricCard: View {
    let title: String
    let systemImage: String
    let tint: Color
    let points: [ChartPoint]
    let snapshot: HealthSnapshot
    let unit: String
    var digits: Int = 0

    var body: some View {
        Card(title: title, subtitle: snapshot.range.title, systemImage: systemImage, tint: tint) {
            ChartHeader(summary: Summaries.cumulative(points, range: snapshot.range), unit: unit, digits: digits)
            MetricBarChart(points: points, range: snapshot.range, interval: snapshot.interval,
                           tint: tint, unit: unit, digits: digits)
            if snapshot.range.showsDailyAverage {
                Text("Each bar is the daily average for that \(snapshot.range == .year ? "month" : "week").")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
