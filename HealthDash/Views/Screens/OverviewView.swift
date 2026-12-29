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

            ReadinessCard()

            if let story = store.analysis?.story { StoryCard(story: story) }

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

            FoodCard()

            RecordsCard()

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
        }
        .modifier(LoadsAnalysis())
    }

    private func sum(_ points: [ChartPoint]) -> Double {
        points.reduce(0) { $0 + $1.value }
    }

    private func latest(_ points: [ChartPoint], digits: Int = 0) -> String {
        points.last.map { Fmt.number($0.value, digits: digits) } ?? "–"
    }
}
