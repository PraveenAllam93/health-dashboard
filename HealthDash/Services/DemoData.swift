import Foundation
import HealthKit

/// Repeatable random numbers, so demo dashboards look the same every time.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Realistic made-up data for the Simulator, screenshots, or trying the app before connecting Health.
enum DemoData {
    private struct Day {
        let steps: Double
        let energy: Double
        let exercise: Double
        let distance: Double
        let resting: Double
        let hrv: Double
        let walking: Double
        let hrLow: Double
        let hrHigh: Double
        let hrAverage: Double
        let stand: Double
    }

    private static var calendar: Calendar { .current }

    private static func dayNumber(_ date: Date) -> UInt64 {
        UInt64(max(0, Int(calendar.startOfDay(for: date).timeIntervalSinceReferenceDate / 86_400)))
    }

    private static func rng(_ date: Date, salt: UInt64) -> SeededRandom {
        SeededRandom(seed: dayNumber(date) &* 1_000_003 &+ salt)
    }

    private static func day(_ date: Date) -> Day {
        var r = rng(date, salt: 1)
        let weekday = calendar.component(.weekday, from: date)
        let weekend = weekday == 1 || weekday == 7
        let trend = sin(date.timeIntervalSinceReferenceDate / (86_400 * 40))
        let steps = max(1_800, (weekend ? 10_800 : 7_900) + trend * 1_300 + Double.random(in: -2_600...3_800, using: &r))
        let exercise = max(6, (weekend ? 70 : 34) + trend * 6 + Double.random(in: -22...30, using: &r))
        let energy = 160 + steps * 0.034 + exercise * 4.8 + Double.random(in: -50...60, using: &r)
        let resting = 61 - trend * 2.5 + Double.random(in: -2.5...2.5, using: &r)
        var hrv = 47 + trend * 6 + Double.random(in: -9...11, using: &r)
        // Links between days, so the Insights page has something true to find in demo data.
        if let night = night(wakingOn: date, now: .distantFuture) { hrv += (night.asleep / 3600 - 7) * 7 }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: date) {
            hrv -= workouts(on: yesterday, now: .distantFuture).contains { $0.activityType == .cricket } ? 7 : 0
        }
        let walking = resting + 37 + Double.random(in: -4...4, using: &r)
        let high = 118 + exercise * 0.75 + Double.random(in: -8...20, using: &r)
        return Day(steps: steps, energy: energy, exercise: exercise, distance: steps * 0.00076,
                   resting: resting, hrv: hrv, walking: walking,
                   hrLow: resting - 7 + Double.random(in: -3...2, using: &r),
                   hrHigh: min(195, high),
                   hrAverage: resting + 18 + Double.random(in: -4...6, using: &r),
                   stand: Double(Int.random(in: 8...15, using: &r)))
    }

    /// Share of a day's steps that happen in each hour.
    private static let hourWeights: [Double] = {
        let raw: [Double] = [0.1, 0.05, 0.05, 0.05, 0.1, 0.4, 1.6, 4.2, 6.0, 5.2, 4.1, 4.6,
                             6.2, 5.5, 4.4, 4.2, 4.8, 6.6, 8.4, 7.6, 5.4, 3.4, 1.8, 0.6]
        let total = raw.reduce(0, +)
        return raw.map { $0 / total }
    }()

    private static func elapsedShare(of date: Date, now: Date) -> Double {
        guard calendar.isDate(date, inSameDayAs: now) else { return 1 }
        let hour = calendar.component(.hour, from: now)
        let minute = Double(calendar.component(.minute, from: now)) / 60
        let full = hourWeights.prefix(hour).reduce(0, +)
        return full + hourWeights[min(23, hour)] * minute
    }

    // MARK: Snapshot

    static func snapshot(for range: TimeRange, now: Date = .now) -> HealthSnapshot {
        let interval = range.interval(now: now)
        var s = HealthSnapshot(range: range, interval: interval)

        var days: [Date] = []
        var cursor = interval.start
        while cursor < interval.end, cursor <= now {
            days.append(cursor)
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? interval.end
        }

        if range == .day {
            fillHourly(&s, now: now)
        } else {
            fillBuckets(&s, range: range, days: days, now: now)
        }

        s.sleep = days.compactMap { night(wakingOn: $0, now: now) }
        s.workouts = days.flatMap { workouts(on: $0, now: now) }.sorted { $0.start > $1.start }
        s.activity = days.map { d in
            let v = day(d)
            let share = elapsedShare(of: d, now: now)
            return ActivityDay(date: d, move: v.energy * share, moveGoal: 520,
                               exercise: v.exercise * share, exerciseGoal: 30,
                               stand: (v.stand * share).rounded(), standGoal: 12)
        }
        s.vo2Max = vo2Samples(from: min(interval.start, calendar.date(byAdding: .day, value: -90, to: now) ?? interval.start), to: now)
        return s
    }

    static func history(days count: Int = 365, maxHR: Int, now: Date = .now) -> [DayRecord] {
        let today = calendar.startOfDay(for: now)
        let dates = (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var steps: [Date: Double] = [:], exercise: [Date: Double] = [:], resting: [Date: Double] = [:], hrv: [Date: Double] = [:]
        for d in dates {
            let v = day(d)
            steps[d] = v.steps * elapsedShare(of: d, now: now)
            exercise[d] = v.exercise
            resting[d] = v.resting
            hrv[d] = v.hrv
        }
        return HistoryBuilder.build(start: dates.first ?? today, count: count, steps: steps, exercise: exercise, resting: resting, hrv: hrv,
                                    nights: dates.compactMap { night(wakingOn: $0, now: now) },
                                    workouts: dates.flatMap { workouts(on: $0, now: now) }, maxHR: maxHR)
    }

    private static func fillHourly(_ s: inout HealthSnapshot, now: Date) {
        let start = s.interval.start
        let today = day(start)
        var r = rng(start, salt: 7)
        let hours = (0..<24).compactMap { h -> Date? in
            guard let d = calendar.date(byAdding: .hour, value: h, to: start), d <= now else { return nil }
            return d
        }
        for (index, hour) in hours.enumerated() {
            var w = hourWeights[index]
            if hour > now.addingTimeInterval(-3600) {
                w *= Double(calendar.component(.minute, from: now)) / 60
            }
            s.steps.append(ChartPoint(date: hour, value: today.steps * w))
            s.activeEnergy.append(ChartPoint(date: hour, value: today.energy * w))
            s.exerciseMinutes.append(ChartPoint(date: hour, value: today.exercise * w))
            s.distance.append(ChartPoint(date: hour, value: today.distance * w))
            let busy = hourWeights[index] * 24
            let low = today.resting - 4 + Double.random(in: -2...3, using: &r)
            let high = min(185, today.resting + 12 + busy * 22 + Double.random(in: 0...18, using: &r))
            s.heartRate.append(RangePoint(date: hour, min: low, max: high, average: (low + high) / 2 - 6))
            if index % 3 == 1 {
                s.hrv.append(ChartPoint(date: hour, value: today.hrv + Double.random(in: -12...12, using: &r)))
            }
        }
        if let wake = calendar.date(byAdding: .hour, value: 7, to: start), wake <= now {
            s.restingHeartRate = [ChartPoint(date: wake, value: today.resting)]
            s.walkingHeartRate = [ChartPoint(date: wake, value: today.walking)]
        }
    }

    private static func fillBuckets(_ s: inout HealthSnapshot, range: TimeRange, days: [Date], now: Date) {
        var bucketStart = s.interval.start
        while bucketStart < s.interval.end, bucketStart <= now {
            let bucketEnd = calendar.date(byAdding: range.bucket, to: bucketStart) ?? s.interval.end
            let inBucket = days.filter { $0 >= bucketStart && $0 < bucketEnd }
            let values = inBucket.map { (date: $0, day: day($0), share: elapsedShare(of: $0, now: now)) }
            guard !values.isEmpty else { bucketStart = bucketEnd; continue }

            func total(_ key: (Day) -> Double) -> Double {
                let sum = values.reduce(0) { $0 + key($1.day) * $1.share }
                return range.showsDailyAverage ? sum / Double(values.count) : sum
            }
            func mean(_ key: (Day) -> Double) -> Double {
                values.reduce(0) { $0 + key($1.day) } / Double(values.count)
            }

            s.steps.append(ChartPoint(date: bucketStart, value: total { $0.steps }))
            s.activeEnergy.append(ChartPoint(date: bucketStart, value: total { $0.energy }))
            s.exerciseMinutes.append(ChartPoint(date: bucketStart, value: total { $0.exercise }))
            s.distance.append(ChartPoint(date: bucketStart, value: total { $0.distance }))
            s.restingHeartRate.append(ChartPoint(date: bucketStart, value: mean { $0.resting }))
            s.hrv.append(ChartPoint(date: bucketStart, value: mean { $0.hrv }))
            s.walkingHeartRate.append(ChartPoint(date: bucketStart, value: mean { $0.walking }))
            s.heartRate.append(RangePoint(date: bucketStart,
                                          min: values.map { $0.day.hrLow }.min() ?? 0,
                                          max: values.map { $0.day.hrHigh }.max() ?? 0,
                                          average: mean { $0.hrAverage }))
            bucketStart = bucketEnd
        }
    }

    // MARK: Sleep

    private static func night(wakingOn date: Date, now: Date) -> SleepNight? {
        var r = rng(date, salt: 3)
        let weekday = calendar.component(.weekday, from: date)
        let lateNight = weekday == 1 || weekday == 7
        let bedOffset = Double.random(in: 0...80, using: &r) + (lateNight ? 50 : 0)
        guard let evening = calendar.date(byAdding: .hour, value: -1, to: calendar.startOfDay(for: date)) else { return nil }
        var t = evening.addingTimeInterval(-15 * 60 + bedOffset * 60)   // around 10:45 PM
        let target = Double.random(in: 6.2...8.1, using: &r) * 3600
        let end = t.addingTimeInterval(target)
        guard end <= now else { return nil }

        var segments: [SleepSegment] = []
        func add(_ stage: SleepStage, minutes: Double) {
            let next = min(end, t.addingTimeInterval(minutes * 60))
            if next > t { segments.append(SleepSegment(stage: stage, start: t, end: next)) }
            t = next
        }
        add(.awake, minutes: Double.random(in: 4...14, using: &r))
        var cycle = 0
        while t < end {
            let early = cycle < 2
            add(.core, minutes: Double.random(in: 18...40, using: &r))
            add(.deep, minutes: early ? Double.random(in: 22...42, using: &r) : Double.random(in: 4...14, using: &r))
            add(.core, minutes: Double.random(in: 10...25, using: &r))
            add(.rem, minutes: early ? Double.random(in: 8...16, using: &r) : Double.random(in: 18...34, using: &r))
            if Double.random(in: 0...1, using: &r) < 0.35 { add(.awake, minutes: Double.random(in: 1...6, using: &r)) }
            cycle += 1
        }
        return SleepNight(date: calendar.startOfDay(for: date), segments: segments)
    }

    // MARK: Workouts

    static func workouts(onDay date: Date, now: Date) -> [WorkoutSummary] { workouts(on: date, now: now) }

    private static func workouts(on date: Date, now: Date) -> [WorkoutSummary] {
        var r = rng(date, salt: 5)
        let weekday = calendar.component(.weekday, from: date)
        var plans: [(HKWorkoutActivityType, Double, Double)] = []   // type, start hour, minutes
        switch weekday {
        case 7: plans.append((.cricket, 7, Double.random(in: 120...190, using: &r)))
        case 1: plans.append((.cycling, 6.5, Double.random(in: 80...170, using: &r)))
        default:
            let roll = Double.random(in: 0...1, using: &r)
            if roll < 0.25 { plans.append((.running, 6.5, Double.random(in: 28...50, using: &r))) }
            else if roll < 0.45 { plans.append((.traditionalStrengthTraining, 18.5, Double.random(in: 35...60, using: &r))) }
            else if roll < 0.60 { plans.append((.walking, 19, Double.random(in: 25...45, using: &r))) }
            else if roll < 0.68 { plans.append((.cricket, 17, Double.random(in: 70...110, using: &r))) }
        }

        var result: [WorkoutSummary] = []
        for (index, plan) in plans.enumerated() {
            let (type, hour, minutes) = plan
            let start = calendar.startOfDay(for: date).addingTimeInterval(hour * 3600)
            let end = start.addingTimeInterval(minutes * 60)
            guard end <= now else { continue }
            let intensity = baseHeartRate(type)
            var km: Double?
            switch type {
            case .cycling: km = minutes / 60 * Double.random(in: 20...26, using: &r)
            case .running: km = minutes / 60 * Double.random(in: 9...11.5, using: &r)
            case .walking: km = minutes / 60 * Double.random(in: 4.5...5.8, using: &r)
            default: km = nil
            }
            let idString = String(format: "D0D0D0D0-0000-4000-8000-%04X%08X",
                                  UInt32(index), UInt32(truncatingIfNeeded: dayNumber(date)))
            result.append(WorkoutSummary(
                id: UUID(uuidString: idString) ?? UUID(),
                activityType: type,
                start: start,
                end: end,
                duration: minutes * 60,
                energy: minutes * intensity.kcalPerMinute * Double.random(in: 0.9...1.1, using: &r),
                distance: km,
                averageHeartRate: intensity.base + 8,
                maxHeartRate: min(195, intensity.base + intensity.swing + 22),
                isDemo: true
            ))
        }
        return result
    }

    private static func baseHeartRate(_ type: HKWorkoutActivityType) -> (base: Double, swing: Double, kcalPerMinute: Double) {
        switch type {
        case .cricket: return (108, 40, 6.5)
        case .cycling: return (132, 22, 9.5)
        case .running: return (152, 16, 12)
        case .traditionalStrengthTraining: return (112, 28, 6)
        case .walking: return (102, 10, 4.5)
        default: return (120, 20, 7)
        }
    }

    /// A believable heart rate trace for a demo workout, one reading every 5 seconds.
    static func heartRate(for workout: WorkoutSummary, maxHR: Int) -> [HeartRateSample] {
        var r = SeededRandom(seed: UInt64(abs(workout.start.timeIntervalSinceReferenceDate)))
        let profile = baseHeartRate(workout.activityType)
        var out: [HeartRateSample] = []
        var t = workout.start
        var value = 85.0
        let total = max(1, workout.duration)
        while t <= workout.end {
            let p = t.timeIntervalSince(workout.start) / total
            let warm = min(1, p * 12)
            let cool = p > 0.94 ? (1 - p) / 0.06 : 1
            let wave = sin(p * .pi * 9) * profile.swing * 0.45 + sin(p * .pi * 31) * profile.swing * 0.25
            let roll = Double.random(in: 0...1, using: &r)
            let burst = (workout.activityType == .cricket && roll < 0.004) ? profile.swing : 0
            let goal = 80 + (profile.base - 80 + wave) * warm * cool + burst
            value += (goal - value) * 0.12 + Double.random(in: -2.5...2.5, using: &r)
            out.append(HeartRateSample(date: t, bpm: min(Double(maxHR) + 5, max(60, value))))
            t = t.addingTimeInterval(5)
        }
        return out
    }

    // MARK: VO2 max

    private static func vo2Samples(from start: Date, to end: Date) -> [ChartPoint] {
        var points: [ChartPoint] = []
        var t = calendar.startOfDay(for: start)
        while t <= end {
            var r = rng(t, salt: 9)
            let trend = sin(t.timeIntervalSinceReferenceDate / (86_400 * 70))
            let value = 43.2 + trend * 1.6 + Double.random(in: -0.6...0.6, using: &r)
            points.append(ChartPoint(date: t.addingTimeInterval(9 * 3600), value: value))
            t = calendar.date(byAdding: .day, value: Int.random(in: 3...6, using: &r), to: t) ?? end.addingTimeInterval(1)
        }
        return points.filter { $0.date <= end }
    }
}
