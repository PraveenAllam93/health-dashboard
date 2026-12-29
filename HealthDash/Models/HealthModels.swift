import Foundation
import HealthKit
import SwiftUI

/// One value at one point in time (a bucket, or a single sample).
struct ChartPoint: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    let value: Double
}

/// Min / max / average for one bucket, used for heart rate.
struct RangePoint: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    let min: Double
    let max: Double
    let average: Double
}

struct HeartRateSample: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    let bpm: Double
}

/// One day's Activity rings.
struct ActivityDay: Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let move: Double
    let moveGoal: Double
    let exercise: Double
    let exerciseGoal: Double
    let stand: Double
    let standGoal: Double

    var moveProgress: Double { moveGoal > 0 ? move / moveGoal : 0 }
    var exerciseProgress: Double { exerciseGoal > 0 ? exercise / exerciseGoal : 0 }
    var standProgress: Double { standGoal > 0 ? stand / standGoal : 0 }
    var closedMove: Bool { moveProgress >= 1 }
    var closedExercise: Bool { exerciseProgress >= 1 }
    var closedStand: Bool { standProgress >= 1 }
    var closedAll: Bool { closedMove && closedExercise && closedStand }
}

struct WorkoutSummary: Identifiable, Hashable {
    let id: UUID
    let activityType: HKWorkoutActivityType
    let start: Date
    let end: Date
    let duration: TimeInterval
    let energy: Double?          // kcal
    let distance: Double?        // km
    let averageHeartRate: Double?
    let maxHeartRate: Double?
    var isDemo = false

    /// Average speed in km/h, when a distance was recorded.
    var averageSpeed: Double? {
        guard let distance, distance > 0, duration > 0 else { return nil }
        return distance / (duration / 3600)
    }
}

/// Everything one dashboard range needs.
struct HealthSnapshot {
    let range: TimeRange
    let interval: DateInterval
    var steps: [ChartPoint] = []
    var activeEnergy: [ChartPoint] = []
    var exerciseMinutes: [ChartPoint] = []
    var distance: [ChartPoint] = []
    var heartRate: [RangePoint] = []
    var restingHeartRate: [ChartPoint] = []
    var hrv: [ChartPoint] = []
    var walkingHeartRate: [ChartPoint] = []
    var vo2Max: [ChartPoint] = []
    var sleep: [SleepNight] = []
    var workouts: [WorkoutSummary] = []
    var activity: [ActivityDay] = []

    static func empty(_ range: TimeRange) -> HealthSnapshot {
        HealthSnapshot(range: range, interval: range.interval())
    }
}

// MARK: - Summaries shown above charts

struct MetricSummary {
    let primary: Double
    let primaryLabel: String
    var secondary: Double? = nil
    var secondaryLabel: String? = nil
}

enum Summaries {
    /// For totals such as steps or energy.
    static func cumulative(_ points: [ChartPoint], range: TimeRange) -> MetricSummary {
        let sum = points.reduce(0) { $0 + $1.value }
        switch range {
        case .day:
            return MetricSummary(primary: sum, primaryLabel: "Total today")
        case .week, .month:
            let avg = points.isEmpty ? 0 : sum / Double(points.count)
            return MetricSummary(primary: avg, primaryLabel: "Daily average", secondary: sum, secondaryLabel: "Total")
        case .sixMonths, .year:
            let nonZero = points.filter { $0.value > 0 }
            let avg = nonZero.isEmpty ? 0 : nonZero.reduce(0) { $0 + $1.value } / Double(nonZero.count)
            return MetricSummary(primary: avg, primaryLabel: "Daily average")
        }
    }

    /// For averages such as resting heart rate or HRV.
    static func discrete(_ points: [ChartPoint]) -> MetricSummary {
        guard !points.isEmpty else { return MetricSummary(primary: 0, primaryLabel: "Average") }
        let avg = points.reduce(0) { $0 + $1.value } / Double(points.count)
        return MetricSummary(primary: avg, primaryLabel: "Average", secondary: points.last?.value, secondaryLabel: "Latest")
    }

    static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

// MARK: - Workout types

extension HKWorkoutActivityType {
    var name: String {
        switch self {
        case .cricket: return "Cricket"
        case .cycling: return "Cycling"
        case .running: return "Running"
        case .walking: return "Walking"
        case .hiking: return "Hiking"
        case .swimming: return "Swimming"
        case .yoga: return "Yoga"
        case .traditionalStrengthTraining: return "Strength"
        case .functionalStrengthTraining: return "Functional strength"
        case .highIntensityIntervalTraining: return "HIIT"
        case .badminton: return "Badminton"
        case .tennis: return "Tennis"
        case .tableTennis: return "Table tennis"
        case .soccer: return "Football"
        case .basketball: return "Basketball"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        case .coreTraining: return "Core training"
        case .flexibility: return "Flexibility"
        case .mixedCardio: return "Mixed cardio"
        case .stairClimbing: return "Stairs"
        case .pilates: return "Pilates"
        case .cooldown: return "Cooldown"
        case .climbing: return "Climbing"
        case .martialArts: return "Martial arts"
        default: return "Workout"
        }
    }

    var symbol: String {
        switch self {
        case .cricket: return "figure.cricket"
        case .cycling: return "figure.outdoor.cycle"
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .hiking: return "figure.hiking"
        case .swimming: return "figure.pool.swim"
        case .yoga: return "figure.yoga"
        case .traditionalStrengthTraining: return "figure.strengthtraining.traditional"
        case .functionalStrengthTraining: return "figure.strengthtraining.functional"
        case .highIntensityIntervalTraining: return "figure.highintensity.intervaltraining"
        case .badminton: return "figure.badminton"
        case .tennis: return "figure.tennis"
        case .tableTennis: return "figure.table.tennis"
        case .soccer: return "figure.soccer"
        case .basketball: return "figure.basketball"
        case .elliptical: return "figure.elliptical"
        case .rowing: return "figure.rower"
        case .coreTraining: return "figure.core.training"
        case .flexibility: return "figure.flexibility"
        case .stairClimbing: return "figure.stair.stepper"
        case .pilates: return "figure.pilates"
        case .cooldown: return "figure.cooldown"
        case .climbing: return "figure.climbing"
        case .martialArts: return "figure.martial.arts"
        default: return "figure.mixed.cardio"
        }
    }

    var color: Color {
        switch self {
        case .cricket: return Color(red: 0.10, green: 0.70, blue: 0.45)
        case .cycling: return Color(red: 0.15, green: 0.55, blue: 1.00)
        case .running: return Color(red: 1.00, green: 0.45, blue: 0.20)
        case .walking, .hiking: return Color(red: 0.95, green: 0.70, blue: 0.10)
        case .swimming: return Color(red: 0.10, green: 0.75, blue: 0.90)
        case .yoga, .pilates, .flexibility, .cooldown: return Color(red: 0.65, green: 0.45, blue: 0.95)
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: return Color(red: 0.95, green: 0.25, blue: 0.45)
        case .highIntensityIntervalTraining, .mixedCardio: return Color(red: 1.00, green: 0.30, blue: 0.30)
        case .badminton, .tennis, .tableTennis: return Color(red: 0.55, green: 0.80, blue: 0.15)
        case .soccer, .basketball: return Color(red: 0.95, green: 0.55, blue: 0.15)
        default: return Color(red: 0.45, green: 0.55, blue: 0.70)
        }
    }
}

/// Totals per workout type, for the Workouts tab.
struct WorkoutTypeStat: Identifiable {
    let type: HKWorkoutActivityType
    var count = 0
    var duration: TimeInterval = 0
    var energy: Double = 0
    var distance: Double = 0
    var heartRateTotal: Double = 0
    var heartRateCount = 0

    var id: UInt { type.rawValue }
    var averageHeartRate: Double? { heartRateCount > 0 ? heartRateTotal / Double(heartRateCount) : nil }
    var averageDuration: TimeInterval { count > 0 ? duration / Double(count) : 0 }

    static func group(_ workouts: [WorkoutSummary]) -> [WorkoutTypeStat] {
        var byType: [UInt: WorkoutTypeStat] = [:]
        for w in workouts {
            var stat = byType[w.activityType.rawValue] ?? WorkoutTypeStat(type: w.activityType)
            stat.count += 1
            stat.duration += w.duration
            stat.energy += w.energy ?? 0
            stat.distance += w.distance ?? 0
            if let hr = w.averageHeartRate {
                stat.heartRateTotal += hr
                stat.heartRateCount += 1
            }
            byType[w.activityType.rawValue] = stat
        }
        return byType.values.sorted { $0.duration > $1.duration }
    }
}
