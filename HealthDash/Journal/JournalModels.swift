import Foundation
import SwiftData

// Everything has a default and every relationship is optional, so automatic
// CloudKit sync can be switched on later without migrating the data.

/// One visit to the gym, with or without a workout tracked by the watch.
@Model
final class GymSession {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var title: String = ""
    var start: Date = Date.now
    var end: Date?
    var notes: String = ""
    /// False while you're still training. Unfinished sessions never count in statistics.
    var isFinished: Bool = false

    // The Apple Health workout this belongs to. Type and start time are kept
    // because Health can give the same workout a new ID after a phone restore.
    var workoutID: UUID?
    var workoutType: Int?
    var workoutStart: Date?

    @Relationship(deleteRule: .cascade, inverse: \GymExercise.session)
    var exercises: [GymExercise]?

    init(title: String = "", start: Date = .now) {
        self.title = title
        self.start = start
    }

    var orderedExercises: [GymExercise] { (exercises ?? []).sorted { $0.order < $1.order } }
    var displayTitle: String { title.isEmpty ? "Gym session" : title }
    func touch() { updatedAt = .now }

    func link(to workout: WorkoutSummary) {
        workoutID = workout.id
        workoutType = Int(workout.activityType.rawValue)
        workoutStart = workout.start
        start = workout.start
        end = workout.end
        touch()
    }

    func unlink() {
        workoutID = nil
        workoutType = nil
        workoutStart = nil
        touch()
    }
}

@Model
final class GymExercise {
    var id: UUID = UUID()
    var order: Int = 0
    var name: String = ""
    var muscleRaw: String = Muscle.chest.rawValue
    var session: GymSession?

    @Relationship(deleteRule: .cascade, inverse: \GymSet.exercise)
    var sets: [GymSet]?

    init(name: String, muscle: Muscle, order: Int) {
        self.name = name
        self.muscleRaw = muscle.rawValue
        self.order = order
    }

    var muscle: Muscle { Muscle(rawValue: muscleRaw) ?? .chest }
    var orderedSets: [GymSet] { (sets ?? []).sorted { $0.order < $1.order } }
}

@Model
final class GymSet {
    var id: UUID = UUID()
    var order: Int = 0
    var reps: Int = 0
    /// Kilograms. 0 means body weight only.
    var weight: Double = 0
    var isWarmup: Bool = false
    var isDone: Bool = false
    var exercise: GymExercise?

    init(order: Int, reps: Int, weight: Double, isWarmup: Bool = false, isDone: Bool = false) {
        self.order = order
        self.reps = reps
        self.weight = weight
        self.isWarmup = isWarmup
        self.isDone = isDone
    }
}
