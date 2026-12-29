import Foundation
import SwiftData

/// Changes to gym logs.
@MainActor
enum GymLibrary {
    static func newSession(in context: ModelContext, workout: WorkoutSummary? = nil) -> GymSession {
        let session = GymSession()
        context.insert(session)
        if let workout {
            session.link(to: workout)
            session.isFinished = true   // the training already happened; you're only adding details
        }
        return session
    }

    /// Adds an exercise, starting from what you lifted last time.
    @discardableResult
    static func add(_ name: String, muscle: Muscle, to session: GymSession, history: [GymSession], in context: ModelContext) -> GymExercise {
        let exercise = GymExercise(name: name, muscle: muscle, order: (session.orderedExercises.last?.order ?? -1) + 1)
        context.insert(exercise)
        exercise.session = session
        let previous = lastSets(of: name, before: session, history: history)
        let values = previous.isEmpty ? [SetValue(reps: 0, weight: 0)] : previous
        fill(exercise, with: values, done: session.isFinished, in: context)
        session.touch()
        return exercise
    }

    static func repeatSession(_ old: GymSession, into session: GymSession, in context: ModelContext) {
        var order = (session.orderedExercises.last?.order ?? -1) + 1
        for e in old.orderedExercises {
            let copy = GymExercise(name: e.name, muscle: e.muscle, order: order)
            context.insert(copy)
            copy.session = session
            fill(copy, with: e.orderedSets.filter(\.isDone).map(\.value), done: session.isFinished, in: context)
            order += 1
        }
        if session.title.isEmpty { session.title = old.title }
        session.touch()
    }

    static func addSet(to exercise: GymExercise, in context: ModelContext) {
        let last = exercise.orderedSets.last
        let set = GymSet(order: (last?.order ?? -1) + 1, reps: last?.reps ?? 0, weight: last?.weight ?? 0,
                         isDone: exercise.session?.isFinished ?? false)
        context.insert(set)
        set.exercise = exercise
        exercise.session?.touch()
    }

    static func lastSets(of name: String, before session: GymSession, history: [GymSession]) -> [SetValue] {
        let earlier = history.filter { $0.isFinished && $0.id != session.id && $0.start <= session.start }
            .sorted { $0.start > $1.start }
        for old in earlier {
            let sets = old.orderedExercises.filter { $0.name == name }
                .flatMap { $0.orderedSets.filter { $0.isDone && $0.reps > 0 }.map(\.value) }
            if !sets.isEmpty { return sets }
        }
        return []
    }

    /// Drops blank and unticked sets, then counts the session. A session with only notes is kept.
    /// Returns false when there was nothing to keep.
    @discardableResult
    static func finish(_ session: GymSession, in context: ModelContext) -> Bool {
        for e in session.orderedExercises {
            let bad = e.orderedSets.filter { !$0.isDone || $0.reps <= 0 }
            let keep = e.orderedSets.count - bad.count
            if keep == 0 { context.delete(e) } else { bad.forEach(context.delete) }
        }
        try? context.save()
        guard !(session.exercises ?? []).isEmpty || !session.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            context.delete(session)
            try? context.save()
            return false
        }
        if session.end == nil { session.end = .now }
        session.isFinished = true
        session.touch()
        try? context.save()
        return true
    }

    private static func fill(_ exercise: GymExercise, with values: [SetValue], done: Bool, in context: ModelContext) {
        for (i, v) in values.enumerated() {
            let set = GymSet(order: i, reps: v.reps, weight: v.weight, isWarmup: v.isWarmup, isDone: done)
            context.insert(set)
            set.exercise = exercise
        }
    }
}
