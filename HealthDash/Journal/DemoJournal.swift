import Foundation
import SwiftData

/// Made-up gym logs that line up with the demo workouts.
@MainActor
enum DemoJournal {
    private static let plans: [(title: String, lifts: [(name: String, start: Double, gain: Double, reps: Int, sets: Int)])] = [
        ("Push", [("Bench press", 60, 14, 8, 4), ("Overhead press", 35, 7, 8, 3), ("Lateral raise", 8, 3, 12, 3), ("Triceps pushdown", 22, 7, 12, 3)]),
        ("Pull", [("Deadlift", 95, 28, 5, 3), ("Lat pulldown", 50, 11, 10, 4), ("Seated cable row", 45, 11, 10, 3), ("Barbell curl", 22, 5, 10, 3)]),
        ("Legs", [("Back squat", 75, 21, 6, 4), ("Romanian deadlift", 60, 16, 8, 3), ("Leg extension", 40, 10, 12, 3), ("Hanging leg raise", 0, 0, 12, 3)])
    ]

    static func fill(_ context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        let days = 210
        var index = 0
        for back in stride(from: days, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now)) else { continue }
            let tracked = DemoData.workouts(onDay: day, now: now).first { $0.activityType == .traditionalStrengthTraining }
            let weekday = calendar.component(.weekday, from: day)
            let evening = day.addingTimeInterval(18.5 * 3600)
            guard tracked != nil || ([2, 4, 6].contains(weekday) && evening.addingTimeInterval(3600) < now) else { continue }

            var r = SeededRandom(seed: UInt64(max(0, day.timeIntervalSinceReferenceDate)))
            let plan = plans[index % plans.count]
            index += 1
            let session = GymSession(title: plan.title, start: evening)
            context.insert(session)
            if let tracked { session.link(to: tracked) } else { session.end = evening.addingTimeInterval(3300) }
            session.isFinished = true
            let done = 1 - Double(back) / Double(days)
            for (i, lift) in plan.lifts.enumerated() {
                let exercise = GymExercise(name: lift.name, muscle: ExerciseCatalog.info(lift.name)?.primary ?? .chest, order: i)
                context.insert(exercise)
                exercise.session = session
                let raw = lift.start + lift.gain * pow(done, 0.8) + Double.random(in: -1.5...1.5, using: &r)
                let weight = lift.start == 0 ? 0 : (raw / 2.5).rounded() * 2.5
                for s in 0..<lift.sets {
                    let set = GymSet(order: s, reps: max(3, lift.reps + (s == lift.sets - 1 ? -1 : 0) + Int.random(in: -1...1, using: &r)),
                                     weight: weight, isDone: true)
                    context.insert(set)
                    set.exercise = exercise
                }
            }
        }
        addFood(context, now: now, calendar: calendar)
        try? context.save()
    }

    private static func addFood(_ context: ModelContext, now: Date, calendar: Calendar) {
        let menu: [(hour: Double, options: [(name: String, kcal: Double, protein: Double, carbs: Double, fat: Double)])] = [
            (8.5, [("Idli, sambar and chutney", 380, 13, 66, 7), ("Oats with banana", 340, 12, 58, 7), ("Masala omelette and toast", 420, 24, 30, 22)]),
            (13, [("Rice, dal and beans", 640, 22, 104, 14), ("Chicken curry and 3 rotis", 720, 46, 68, 28), ("Curd rice and pickle", 520, 14, 82, 15)]),
            (17, [("Filter coffee and nuts", 210, 6, 14, 15), ("Whey shake", 180, 27, 9, 3)]),
            (20.5, [("Paneer and 2 rotis", 610, 28, 52, 32), ("Grilled fish and salad", 430, 42, 14, 22), ("Egg fried rice", 660, 24, 86, 24)])
        ]
        for back in 0..<14 where back != 5 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now)) else { continue }
            for (i, meal) in menu.enumerated() {
                let time = day.addingTimeInterval(meal.hour * 3600)
                guard time <= now else { continue }
                let dish = meal.options[(back + i) % meal.options.count]
                let entry = FoodEntry(date: time)
                entry.name = dish.name
                entry.kcal = dish.kcal; entry.protein = dish.protein; entry.carbs = dish.carbs; entry.fat = dish.fat
                context.insert(entry)
            }
        }
    }
}
