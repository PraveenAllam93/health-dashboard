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

    struct FoodItem: Codable, Equatable {
        let id: UUID, createdAt: Date, updatedAt: Date, date: Date, name: String, meal: String, kcal: Double
        let protein: Double?, carbs: Double?, fat: Double?
        let notes: String
        let photoID: UUID?, estimatedBy: String?, kcalLow: Double?, kcalHigh: Double?
    }

    var sessions: [SessionItem]
    /// Missing in backups made before the food log existed.
    var foods: [FoodItem]?
    var isEmpty: Bool { sessions.isEmpty && (foods ?? []).isEmpty }
    var photoIDs: [UUID] { (foods ?? []).compactMap(\.photoID) }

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
        foods = try context.fetch(FetchDescriptor<FoodEntry>()).map { f in
            FoodItem(id: f.id, createdAt: f.createdAt, updatedAt: f.updatedAt, date: f.date, name: f.name, meal: f.mealRaw, kcal: f.kcal,
                     protein: f.protein, carbs: f.carbs, fat: f.fat, notes: f.notes, photoID: f.photoID,
                     estimatedBy: f.estimatedBy, kcalLow: f.kcalLow, kcalHigh: f.kcalHigh)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    struct RestoreResult: Equatable { var added = 0; var updated = 0; var unchanged = 0; var missingPhotos = 0 }

    /// Adds what's missing and replaces only older copies. It never deletes a log that's on the phone.
    @MainActor
    func restore(into context: ModelContext) throws -> RestoreResult {
        var result = RestoreResult()
        var existing: [UUID: GymSession] = [:]
        for s in try context.fetch(FetchDescriptor<GymSession>()) { existing[s.id] = s }
        var meals: [UUID: FoodEntry] = [:]
        for f in try context.fetch(FetchDescriptor<FoodEntry>()) { meals[f.id] = f }
        do {
            for item in foods ?? [] {
                let food: FoodEntry
                if let old = meals[item.id] {
                    guard item.updatedAt > old.updatedAt else { result.unchanged += 1; continue }
                    food = old
                    result.updated += 1
                } else {
                    food = FoodEntry()
                    food.id = item.id
                    context.insert(food)
                    result.added += 1
                }
                food.createdAt = item.createdAt; food.updatedAt = item.updatedAt; food.date = item.date
                food.name = item.name; food.mealRaw = item.meal; food.kcal = item.kcal
                food.protein = item.protein; food.carbs = item.carbs; food.fat = item.fat
                food.notes = item.notes; food.photoID = item.photoID; food.estimatedBy = item.estimatedBy
                food.kcalLow = item.kcalLow; food.kcalHigh = item.kcalHigh
            }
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
