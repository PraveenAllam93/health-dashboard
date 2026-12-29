import Foundation
import HealthKit

extension HealthKitService {
    /// One record per day for the last year, ending today.
    func history(days count: Int = 365, maxHR: Int, now: Date = .now) async -> [DayRecord] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(count - 1), to: today) else { return [] }
        let interval = DateInterval(start: start, end: now)
        async let steps = daily(.stepCount, unit: .count(), sum: true, in: interval)
        async let exercise = daily(.appleExerciseTime, unit: .minute(), sum: true, in: interval)
        async let resting = daily(.restingHeartRate, unit: .bpm, sum: false, in: interval)
        async let hrv = daily(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), sum: false, in: interval)
        async let nights = sleepNights(in: interval)
        async let workouts = workoutSummaries(in: interval)
        return HistoryBuilder.build(start: start, count: count,
                                    steps: (try? await steps) ?? [:], exercise: (try? await exercise) ?? [:],
                                    resting: (try? await resting) ?? [:], hrv: (try? await hrv) ?? [:],
                                    nights: (try? await nights) ?? [], workouts: (try? await workouts) ?? [], maxHR: maxHR)
    }
}

enum HistoryBuilder {
    static func build(start: Date, count: Int, steps: [Date: Double], exercise: [Date: Double], resting: [Date: Double], hrv: [Date: Double],
                      nights: [SleepNight], workouts: [WorkoutSummary], maxHR: Int, calendar: Calendar = .current) -> [DayRecord] {
        let nightByDay = Dictionary(nights.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let workoutsByDay = Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.start) }
        let usualResting = Stats.mean(Array(resting.values))
        return (0..<count).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start).map(calendar.startOfDay) else { return nil }
            var r = DayRecord(date: day)
            r.steps = steps[day].flatMap { $0 > 0 ? $0 : nil }   // zero means the phone and watch were off
            r.exercise = exercise[day]
            r.resting = resting[day]
            r.hrv = hrv[day]
            if let n = nightByDay[day], n.asleep >= 2 * 3600 {   // shorter is a nap or a flat battery
                r.sleep = n.asleep / 3600
                r.bedtime = n.hoursAfterEvening(n.bedtime, calendar: calendar)
                if n.hasStages { r.deepRemShare = (n.duration(.deep) + n.duration(.rem)) / n.asleep }
            }
            r.sessions = (workoutsByDay[day] ?? []).map { w in
                .init(type: w.activityType.name, minutes: w.duration / 60,
                      effort: DayRecord.effort(minutes: w.duration / 60, averageHR: w.averageHeartRate, resting: resting[day] ?? usualResting, maxHR: maxHR),
                      endHour: w.end.timeIntervalSince(day) / 3600)
            }
            return r
        }
    }
}
