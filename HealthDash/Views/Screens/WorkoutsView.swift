import SwiftUI
import Charts
import HealthKit

struct WorkoutsView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        DashboardPage(title: "Workouts", tint: Theme.workouts) {
            let s = store.snapshot(store.range)
            let stats = WorkoutTypeStat.group(s.workouts)

            TileGrid {
                StatTile(title: "Workouts", value: "\(s.workouts.count)", systemImage: "number",
                         tint: Theme.workouts, footnote: s.range.title)
                StatTile(title: "Time", value: Fmt.duration(s.workouts.reduce(0) { $0 + $1.duration }),
                         systemImage: "timer", tint: Theme.exercise, footnote: "Total")
                StatTile(title: "Energy", value: Fmt.number(s.workouts.reduce(0) { $0 + ($1.energy ?? 0) }), unit: "kcal",
                         systemImage: "flame.fill", tint: Theme.energy, footnote: "Active, total")
                StatTile(title: "Distance", value: Fmt.number(s.workouts.reduce(0) { $0 + ($1.distance ?? 0) }, digits: 1), unit: "km",
                         systemImage: "map.fill", tint: Theme.distance, footnote: "All workouts")
            }

            if s.workouts.isEmpty {
                Card(title: "No workouts", systemImage: "figure.mixed.cardio", tint: Theme.workouts) {
                    EmptyState(text: "Workouts you record on your Apple Watch or iPhone show up here.",
                               systemImage: "applewatch")
                }
            } else {
                Card(title: "Time by activity", subtitle: s.range.title, systemImage: "chart.pie.fill", tint: Theme.workouts) {
                    TypeDonut(stats: stats)
                }

                if s.range != .day {
                    Card(title: "Workout minutes", subtitle: s.range.title, systemImage: "chart.bar.fill", tint: Theme.workouts) {
                        WorkoutMinutesChart(snapshot: s, stats: stats)
                    }
                }

                ForEach(stats.prefix(2)) { stat in
                    TypeSpotlight(stat: stat)
                }

                Card(title: "All workouts", subtitle: "\(s.workouts.count)", systemImage: "list.bullet", tint: Theme.workouts) {
                    LazyVStack(spacing: 0) {
                        ForEach(s.workouts) { w in
                            NavigationLink(value: w) { WorkoutRow(workout: w) }
                                .buttonStyle(.plain)
                            if w.id != s.workouts.last?.id { Divider().padding(.leading, 52) }
                        }
                    }
                }
            }
        }
    }
}

struct WorkoutRow: View {
    let workout: WorkoutSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: workout.activityType.symbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(workout.activityType.color.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.activityType.name)
                    .font(.subheadline.weight(.semibold))
                Text(workout.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.duration(workout.duration))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Text(detailLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var detailLine: String {
        var parts: [String] = []
        if let km = workout.distance { parts.append("\(Fmt.number(km, digits: 1)) km") }
        if let kcal = workout.energy { parts.append("\(Fmt.number(kcal)) kcal") }
        if parts.isEmpty, let hr = workout.averageHeartRate { parts.append("\(Fmt.number(hr)) bpm") }
        return parts.joined(separator: " · ")
    }
}

struct TypeDonut: View {
    let stats: [WorkoutTypeStat]

    var body: some View {
        let total = stats.reduce(0) { $0 + $1.duration }
        HStack(spacing: 16) {
            Chart(stats) { stat in
                SectorMark(angle: .value("Minutes", stat.duration / 60),
                           innerRadius: .ratio(0.62),
                           angularInset: 2)
                    .cornerRadius(4)
                    .foregroundStyle(stat.type.color.gradient)
            }
            .chartBackground { _ in
                VStack(spacing: 0) {
                    Text(Fmt.duration(total))
                        .font(.system(.headline, design: .rounded).weight(.bold))
                    Text("total")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 140, height: 140)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(stats.prefix(6)) { stat in
                    HStack(spacing: 8) {
                        Circle().fill(stat.type.color).frame(width: 8, height: 8)
                        Text(stat.type.name)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(total > 0 ? "\(Int((stat.duration / total * 100).rounded()))%" : "–")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct MinutesBucket: Identifiable {
    let id = UUID()
    let date: Date
    let typeName: String
    let minutes: Double
}

struct WorkoutMinutesChart: View {
    let snapshot: HealthSnapshot
    let stats: [WorkoutTypeStat]

    private var buckets: [MinutesBucket] {
        let calendar = Calendar.current
        let unit = snapshot.range.unit
        var totals: [Date: [String: Double]] = [:]
        for w in snapshot.workouts {
            let start = calendar.dateInterval(of: unit, for: w.start)?.start ?? w.start
            totals[start, default: [:]][w.activityType.name, default: 0] += w.duration / 60
        }
        return totals.flatMap { date, byType in
            byType.map { MinutesBucket(date: date, typeName: $0.key, minutes: $0.value) }
        }
        .sorted { $0.date < $1.date }
    }

    /// One colour per activity name (several unusual types can share the name "Workout").
    private var legend: [(name: String, color: Color)] {
        var seen = Set<String>()
        var out: [(name: String, color: Color)] = []
        for stat in stats where seen.insert(stat.type.name).inserted {
            out.append((name: stat.type.name, color: stat.type.color))
        }
        return out
    }

    var body: some View {
        Chart(buckets) { b in
            BarMark(x: .value("Date", b.date, unit: snapshot.range.unit),
                    y: .value("Minutes", b.minutes))
                .foregroundStyle(by: .value("Type", b.typeName))
                .cornerRadius(3)
        }
        .chartForegroundStyleScale(domain: legend.map { $0.name }, range: legend.map { $0.color })
        .chartXScale(domain: snapshot.interval.start...snapshot.interval.end)
        .chartXAxis {
            AxisMarks(values: .stride(by: snapshot.range.axisStride.component, count: snapshot.range.axisStride.count)) { _ in
                AxisGridLine()
                AxisValueLabel(format: snapshot.range.axisFormat)
            }
        }
        .chartLegend(position: .bottom, spacing: 12)
        .frame(height: 200)
    }
}

/// A closer look at one of your main activities, such as cricket or cycling.
struct TypeSpotlight: View {
    let stat: WorkoutTypeStat

    var body: some View {
        Card(title: stat.type.name, subtitle: "\(stat.count) session\(stat.count == 1 ? "" : "s")",
             systemImage: stat.type.symbol, tint: stat.type.color) {
            HStack(spacing: 0) {
                figure("Avg time", Fmt.duration(stat.averageDuration))
                figure("Avg heart rate", stat.averageHeartRate.map { "\(Fmt.number($0)) bpm" } ?? "–")
                if stat.distance > 0 {
                    figure("Distance", "\(Fmt.number(stat.distance, digits: 1)) km")
                } else {
                    figure("Energy", "\(Fmt.number(stat.energy)) kcal")
                }
            }
        }
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.headline, design: .rounded).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
