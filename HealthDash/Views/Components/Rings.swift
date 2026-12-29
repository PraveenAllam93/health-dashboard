import SwiftUI

struct GoalRow: View {
    let title: String
    let value: Double
    let goal: Double
    let unit: String
    let color: Color

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(Fmt.number(value)).font(.wide(.headline)).foregroundStyle(color).contentTransition(.numericText())
                Text("of \(Fmt.number(goal)) \(unit)").font(.caption).foregroundStyle(.secondary)
            }
            PixelMeter(progress: goal > 0 ? value / goal : 0, color: color)
        }
        .accessibilityElement(children: .combine)
    }
}

struct RingsCard: View {
    let day: ActivityDay?

    var body: some View {
        Card(title: "Goals today", systemImage: "circle.circle", tint: Theme.move) {
            if let day {
                VStack(spacing: 16) {
                    GoalRow(title: "Move", value: day.move, goal: day.moveGoal, unit: "kcal", color: Theme.move)
                    GoalRow(title: "Exercise", value: day.exercise, goal: day.exerciseGoal, unit: "min", color: Theme.exercise)
                    GoalRow(title: "Stand", value: day.stand, goal: day.standGoal, unit: "hr", color: Theme.stand)
                }
            } else {
                EmptyState(text: "Nothing yet today. Wear your Apple Watch to fill these in.",
                           systemImage: "applewatch")
            }
        }
    }
}

/// Three blocks for each day: move, exercise and stand. Solid means the goal was reached.
struct RingsHistoryCard: View {
    let days: [ActivityDay]

    var body: some View {
        Card(title: "Goals reached", subtitle: "\(days.count) days", systemImage: "checkmark.circle", tint: Theme.exercise) {
            HStack(spacing: 0) {
                closedCount("Move", days.filter(\.closedMove).count, Theme.move)
                closedCount("Exercise", days.filter(\.closedExercise).count, Theme.exercise)
                closedCount("Stand", days.filter(\.closedStand).count, Theme.stand)
                closedCount("All three", days.filter(\.closedAll).count, .primary)
            }
            if days.count <= 31 {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                    ForEach(days) { d in
                        VStack(spacing: 3) {
                            VStack(spacing: 2) {
                                block(d.moveProgress, Theme.move)
                                block(d.exerciseProgress, Theme.exercise)
                                block(d.standProgress, Theme.stand)
                            }
                            Text(d.date.formatted(dayLabelFormat))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func block(_ progress: Double, _ color: Color) -> some View {
        Rectangle().fill(color.opacity(progress >= 1 ? 1 : 0.12 + 0.35 * max(0, progress))).frame(height: 9)
    }

    private var dayLabelFormat: Date.FormatStyle {
        days.count <= 7 ? Date.FormatStyle.dateTime.weekday(.narrow) : Date.FormatStyle.dateTime.day()
    }

    private func closedCount(_ title: String, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.wide(.title3, .bold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
