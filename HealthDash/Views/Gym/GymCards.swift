import SwiftData
import SwiftUI

enum JournalRoute: Hashable { case strength, food, insights, records }

struct GymSessionRow: View {
    let session: GymSession

    var body: some View {
        let sets = session.orderedExercises.flatMap(\.orderedSets).filter { $0.isDone && !$0.isWarmup }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.displayTitle).font(.subheadline.weight(.semibold))
                Text(session.orderedExercises.map(\.name).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(session.start.formatted(.dateTime.day().month(.abbreviated))).font(.caption.weight(.semibold))
                Text("\(sets.count) sets").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// Top of the Workouts tab: start training, continue, or open your strength dashboard.
struct GymHubCard: View {
    let workouts: [WorkoutSummary]
    @Environment(\.modelContext) private var context
    @Query(sort: \GymSession.start, order: .reverse) private var sessions: [GymSession]
    @State private var editing: GymSession?

    var body: some View {
        let open = sessions.first { !$0.isFinished }
        let toLink = unlinkedWorkout
        Card(title: "Strength", systemImage: "dumbbell.fill", tint: Theme.strength) {
            VStack(alignment: .leading, spacing: 14) {
                NavigationLink(value: JournalRoute.strength) {
                    HStack(spacing: 16) {
                        BodyMap(sets: weekSets, selected: .constant(nil))
                            .frame(width: 150, height: 165)
                            .allowsHitTesting(false)   // the whole row opens the Strength page
                        VStack(alignment: .leading, spacing: 6) {
                            Text(headline).font(.headline)
                            Text(weekSets.isEmpty ? "Muscles light up as you log sets." : "Muscles trained in the last 7 days")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                Text("Open Strength")
                                Image(systemName: "chevron.right").imageScale(.small)
                            }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.strength)
                            .padding(.top, 4)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let toLink {
                    NavigationLink(value: toLink) {
                        Label("A gym log may belong to your \(toLink.start.formatted(.dateTime.weekday(.wide))) workout", systemImage: "link")
                            .font(.footnote.weight(.medium))
                    }
                }

                Button {
                    editing = open ?? GymLibrary.newSession(in: context)
                } label: {
                    Label(open == nil ? "Start gym session" : "Continue \(open?.displayTitle ?? "")", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
            .tint(Theme.strength)
        }
        .sheet(item: $editing, onDismiss: removeEmpty) { GymEditor(session: $0) }
    }

    private var weekSets: [Muscle: Double] {
        let week = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        return GymMath.muscleSets(sessions.filter { $0.start >= week }.flatMap(\.logged), from: week, to: .now)
    }

    private var headline: String {
        let week = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        let recent = sessions.filter { $0.isFinished && $0.start >= week }
        if sessions.isEmpty { return "Log your sets, reps and weights" }
        if recent.isEmpty { return "No sessions in the last 7 days" }
        let sets = recent.flatMap(\.logged).reduce(0) { $0 + $1.workingSets.count }
        return "\(recent.count) session\(recent.count == 1 ? "" : "s"), \(sets) sets in 7 days"
    }

    private var unlinkedWorkout: WorkoutSummary? {
        let logs = sessions.filter(\.isFinished).map(\.matchLog)
        guard logs.contains(where: { $0.workoutID == nil }) else { return nil }
        return workouts.first { if case .ask = WorkoutMatcher.match($0, logs: logs) { true } else { false } }
    }

    /// Opening the logger and closing it again shouldn't leave an empty session behind.
    private func removeEmpty() {
        for s in sessions where !s.isFinished && (s.exercises ?? []).isEmpty && s.title.isEmpty && s.notes.isEmpty {
            context.delete(s)
        }
        try? context.save()
    }
}

/// Your sets inside a workout from Apple Health.
struct GymDetailsCard: View {
    let workout: WorkoutSummary
    @Environment(\.modelContext) private var context
    @Query(sort: \GymSession.start, order: .reverse) private var sessions: [GymSession]
    @State private var editing: GymSession?

    var body: some View {
        let match = WorkoutMatcher.match(workout, logs: sessions.filter(\.isFinished).map(\.matchLog))
        Group {
            switch match {
            case .linked(let id), .relink(let id):
                if let session = sessions.first(where: { $0.id == id }) { summary(session) }
            case .ask(let ids):
                ask(sessions.filter { ids.contains($0.id) })
            case .none:
                if WorkoutMatcher.gymTypes.contains(workout.activityType) { empty }
            }
        }
        .tint(Theme.strength)
        .task(id: match) {
            if case .relink(let id) = match, let s = sessions.first(where: { $0.id == id }) {
                s.link(to: workout)
                try? context.save()
            }
        }
        .sheet(item: $editing) { GymEditor(session: $0) }
    }

    private var empty: some View {
        Card(title: "Sets and weights", systemImage: "dumbbell.fill", tint: Theme.strength) {
            Text("Add what you lifted to see it beside your heart rate.")
                .font(.subheadline).foregroundStyle(.secondary)
            addButton
        }
    }

    private var addButton: some View {
        Button { editing = GymLibrary.newSession(in: context, workout: workout) } label: {
            Label("Add details", systemImage: "plus").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }

    private func ask(_ options: [GymSession]) -> some View {
        Card(title: "Is this the same session?", systemImage: "link", tint: Theme.strength) {
            ForEach(options) { s in
                HStack {
                    GymSessionRow(session: s)
                    Button("Link") { s.link(to: workout); try? context.save() }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            }
            Button("No, add new details") { editing = GymLibrary.newSession(in: context, workout: workout) }
                .font(.subheadline)
        }
    }

    private func summary(_ session: GymSession) -> some View {
        let log = session.logged
        return Card(title: session.displayTitle, subtitle: "\(Fmt.number(log.reduce(0) { $0 + $1.volume })) kg lifted",
                    systemImage: "dumbbell.fill", tint: Theme.strength) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(log.enumerated()), id: \.offset) { _, e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.subheadline.weight(.semibold))
                        Text(e.sets.map { ($0.isWarmup ? "W " : "") + GymMath.setText($0) }.joined(separator: "  ·  "))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if !session.notes.isEmpty { Text(session.notes).font(.footnote) }
                Button("Edit", systemImage: "pencil") { editing = session }.font(.subheadline.weight(.semibold))
            }
        }
    }
}
