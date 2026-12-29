import SwiftUI

struct Ring: View {
    let progress: Double
    let color: Color
    let lineWidth: CGFloat

    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: Swift.min(shown, 1))
                .stroke(color.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if shown > 1 {
                // Second lap when you go past your goal.
                Circle()
                    .trim(from: 0, to: Swift.min(shown - 1, 1))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.35), radius: 2)
            }
        }
        .padding(lineWidth / 2)
        .onAppear {
            withAnimation(.easeOut(duration: 1.0)) { shown = progress }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(.easeOut(duration: 0.6)) { shown = newValue }
        }
    }
}

struct ActivityRings: View {
    let move: Double
    let exercise: Double
    let stand: Double
    var lineWidth: CGFloat = 16

    var body: some View {
        ZStack {
            Ring(progress: move, color: Theme.move, lineWidth: lineWidth)
            Ring(progress: exercise, color: Theme.exercise, lineWidth: lineWidth)
                .padding(lineWidth + 2)
            Ring(progress: stand, color: Theme.stand, lineWidth: lineWidth)
                .padding((lineWidth + 2) * 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct RingLegend: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(.headline, design: .rounded).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

struct RingsCard: View {
    let day: ActivityDay?

    var body: some View {
        Card(title: "Activity rings", systemImage: "circle.circle", tint: Theme.move) {
            if let day {
                HStack(spacing: 20) {
                    ActivityRings(move: day.moveProgress, exercise: day.exerciseProgress, stand: day.standProgress, lineWidth: 14)
                        .frame(width: 136, height: 136)
                    VStack(alignment: .leading, spacing: 10) {
                        RingLegend(title: "Move", value: "\(Fmt.number(day.move))/\(Fmt.number(day.moveGoal)) kcal", color: Theme.move)
                        RingLegend(title: "Exercise", value: "\(Fmt.number(day.exercise))/\(Fmt.number(day.exerciseGoal)) min", color: Theme.exercise)
                        RingLegend(title: "Stand", value: "\(Fmt.number(day.stand))/\(Fmt.number(day.standGoal)) hr", color: Theme.stand)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                EmptyState(text: "No Activity rings yet today. Wear your Apple Watch to fill them.",
                           systemImage: "applewatch")
            }
        }
    }
}

/// Mini rings for each day of a week or month, with how often each ring was closed.
struct RingsHistoryCard: View {
    let days: [ActivityDay]

    var body: some View {
        Card(title: "Rings closed", subtitle: "\(days.count) days", systemImage: "checkmark.circle", tint: Theme.exercise) {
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
                            ActivityRings(move: d.moveProgress, exercise: d.exerciseProgress, stand: d.standProgress, lineWidth: 3.5)
                            Text(d.date.formatted(dayLabelFormat))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var dayLabelFormat: Date.FormatStyle {
        days.count <= 7 ? Date.FormatStyle.dateTime.weekday(.narrow) : Date.FormatStyle.dateTime.day()
    }

    private func closedCount(_ title: String, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
