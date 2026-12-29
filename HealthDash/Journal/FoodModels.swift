import Foundation
import SwiftData

enum Meal: String, CaseIterable, Identifiable, Codable {
    case breakfast, lunch, snack, dinner
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .snack: "cup.and.saucer.fill"
        case .dinner: "moon.stars.fill"
        }
    }

    static func at(_ date: Date, calendar: Calendar = .current) -> Meal {
        switch calendar.component(.hour, from: date) {
        case 4..<11: .breakfast
        case 11..<16: .lunch
        case 16..<19: .snack
        default: .dinner
        }
    }
}

@Model
final class FoodEntry {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var date: Date = Date.now
    var name: String = ""
    var mealRaw: String = Meal.lunch.rawValue
    var kcal: Double = 0
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var notes: String = ""
    var photoID: UUID?
    /// Set when the numbers came from an AI estimate, together with its range.
    var estimatedBy: String?
    var kcalLow: Double?
    var kcalHigh: Double?

    init(date: Date = .now) {
        self.date = date
        mealRaw = Meal.at(date).rawValue
    }

    var meal: Meal { Meal(rawValue: mealRaw) ?? .snack }
}

struct FoodDay: Identifiable, Equatable {
    let date: Date
    var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0
    var count = 0
    var id: Date { date }

    static func group(_ entries: [FoodEntry], calendar: Calendar = .current) -> [Date: FoodDay] {
        var out: [Date: FoodDay] = [:]
        for e in entries {
            let day = calendar.startOfDay(for: e.date)
            var d = out[day] ?? FoodDay(date: day)
            d.kcal += e.kcal
            d.protein += e.protein ?? 0
            d.carbs += e.carbs ?? 0
            d.fat += e.fat ?? 0
            d.count += 1
            out[day] = d
        }
        return out
    }
}
