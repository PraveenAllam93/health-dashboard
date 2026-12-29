import Foundation
import SwiftData

/// What goes inside the encrypted file: only things you typed in. Apple Health data is never included.
struct BackupPayload: Codable, Equatable {
    struct SetItem: Codable, Equatable {
        let id: UUID, order: Int, reps: Int, weight: Double, isWarmup: Bool, isDone: Bool
    }
    struct ExerciseItem: Codable, Equatable {
        let id: UUID, order: Int, name: String, muscle: String, sets: [SetItem]
    }
    struct SessionItem: Codable, Equatable {
        let id: UUID, createdAt: Date, updatedAt: Date, title: String, start: Date
        let end: Date?
        let notes: String, isFinished: Bool
        let workoutID: UUID?, workoutType: Int?, workoutStart: Date?
        let exercises: [ExerciseItem]
    }

    var sessions: [SessionItem]
    var isEmpty: Bool { sessions.isEmpty }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys   // same content, same bytes
        return try encoder.encode(self)
    }

    @MainActor
    init(from context: ModelContext) throws {
        sessions = try context.fetch(FetchDescriptor<GymSession>()).map { s in
            SessionItem(id: s.id, createdAt: s.createdAt, updatedAt: s.updatedAt, title: s.title, start: s.start, end: s.end,
                        notes: s.notes, isFinished: s.isFinished, workoutID: s.workoutID, workoutType: s.workoutType,
                        workoutStart: s.workoutStart, exercises: s.orderedExercises.map { e in
                ExerciseItem(id: e.id, order: e.order, name: e.name, muscle: e.muscleRaw, sets: e.orderedSets.map {
                    SetItem(id: $0.id, order: $0.order, reps: $0.reps, weight: $0.weight, isWarmup: $0.isWarmup, isDone: $0.isDone)
                })
            })
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    struct RestoreResult: Equatable { var added = 0; var updated = 0; var unchanged = 0 }

    /// Adds what's missing and replaces only older copies. It never deletes a log that's on the phone.
    @MainActor
    func restore(into context: ModelContext) throws -> RestoreResult {
        var result = RestoreResult()
        var existing: [UUID: GymSession] = [:]
        for s in try context.fetch(FetchDescriptor<GymSession>()) { existing[s.id] = s }
        do {
            for item in sessions {
                let session: GymSession
                if let old = existing[item.id] {
                    guard item.updatedAt > old.updatedAt else { result.unchanged += 1; continue }
                    (old.exercises ?? []).forEach(context.delete)
                    session = old
                    result.updated += 1
                } else {
                    session = GymSession()
                    session.id = item.id
                    context.insert(session)
                    result.added += 1
                }
                session.createdAt = item.createdAt
                session.updatedAt = item.updatedAt
                session.title = item.title
                session.start = item.start
                session.end = item.end
                session.notes = item.notes
                session.isFinished = item.isFinished
                session.workoutID = item.workoutID
                session.workoutType = item.workoutType
                session.workoutStart = item.workoutStart
                for e in item.exercises {
                    let exercise = GymExercise(name: e.name, muscle: Muscle(rawValue: e.muscle) ?? .chest, order: e.order)
                    exercise.id = e.id
                    context.insert(exercise)
                    exercise.session = session
                    for s in e.sets {
                        let set = GymSet(order: s.order, reps: s.reps, weight: s.weight, isWarmup: s.isWarmup, isDone: s.isDone)
                        set.id = s.id
                        context.insert(set)
                        set.exercise = exercise
                    }
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return result
    }
}
