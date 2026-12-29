import Foundation
import HealthKit

/// Decides which gym log belongs to a workout from Apple Health.
enum WorkoutMatcher {
    struct Log: Equatable {
        let id: UUID
        let start: Date
        let end: Date?
        var workoutID: UUID?
        var workoutType: Int?
        var workoutStart: Date?
    }

    enum Match: Equatable {
        case linked(UUID)
        /// Same workout, new Health ID (for example after a phone restore). Safe to relink without asking.
        case relink(UUID)
        /// Could belong together. Ask first.
        case ask([UUID])
        case none
    }

    static let gymTypes: Set<HKWorkoutActivityType> = [
        .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining,
        .highIntensityIntervalTraining, .crossTraining, .mixedCardio, .other
    ]

    static func match(_ workout: WorkoutSummary, logs: [Log]) -> Match {
        if let exact = logs.first(where: { $0.workoutID == workout.id }) { return .linked(exact.id) }

        let moved = logs.filter { log in
            guard log.workoutID != nil, log.workoutType == Int(workout.activityType.rawValue),
                  let start = log.workoutStart else { return false }
            return abs(start.timeIntervalSince(workout.start)) <= 2
        }
        if moved.count == 1 { return .relink(moved[0].id) }
        if moved.count > 1 { return .ask(moved.map(\.id)) }

        guard gymTypes.contains(workout.activityType) else { return .none }
        let slack: TimeInterval = 20 * 60
        let near = logs.filter { log in
            guard log.workoutID == nil else { return false }
            let end = max(log.end ?? log.start, log.start)
            return log.start <= workout.end.addingTimeInterval(slack) && end >= workout.start.addingTimeInterval(-slack)
        }
        return near.isEmpty ? .none : .ask(near.map(\.id))
    }
}

extension GymSession {
    var matchLog: WorkoutMatcher.Log {
        .init(id: id, start: start, end: end, workoutID: workoutID, workoutType: workoutType, workoutStart: workoutStart)
    }
}
