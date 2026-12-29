import Foundation
import HealthKit

extension HKUnit {
    static let bpm = HKUnit.count().unitDivided(by: .minute())
    /// mL per kg per minute, the unit Apple uses for VO2 max (cardio fitness).
    static let vo2Max = HKUnit.literUnit(with: .milli)
        .unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
}

extension SleepStage {
    init?(healthKitValue value: Int) {
        guard let v = HKCategoryValueSleepAnalysis(rawValue: value) else { return nil }
        switch v {
        case .awake: self = .awake
        case .asleepREM: self = .rem
        case .asleepCore: self = .core
        case .asleepDeep: self = .deep
        case .asleepUnspecified: self = .unspecified
        case .inBed: return nil
        @unknown default: return nil
        }
    }
}

enum HealthDataError: Error {
    case noData
}

/// Reads Apple Health. It never writes anything and never sends data off the phone.
final class HealthKitService: @unchecked Sendable {
    private let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let quantityTypes: [HKQuantityTypeIdentifier] = [
        .stepCount, .activeEnergyBurned, .appleExerciseTime, .distanceWalkingRunning,
        .distanceCycling, .distanceSwimming, .heartRate, .restingHeartRate,
        .heartRateVariabilitySDNN, .walkingHeartRateAverage, .vo2Max,
        .bodyMass, .bodyFatPercentage, .waistCircumference
    ]

    var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKObjectType.activitySummaryType(),
            HKCategoryType(.sleepAnalysis),
            HKCharacteristicType(.dateOfBirth)
        ]
        for id in Self.quantityTypes { types.insert(HKQuantityType(id)) }
        return types
    }

    /// Asks for read access only. Apple shows its own permission sheet.
    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    /// True when there's something Apple hasn't asked you about yet, such as after an update that reads more.
    func hasNewPermissions() async -> Bool {
        (try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)) == .shouldRequest
    }

    /// Up to five years of body readings.
    func body(now: Date = .now) async -> [BodyKind: [ChartPoint]] {
        let start = Calendar.current.date(byAdding: .year, value: -5, to: now) ?? now
        let interval = DateInterval(start: start, end: now)
        async let weight = quantitySamples(.bodyMass, unit: .gramUnit(with: .kilo), in: interval)
        async let fat = quantitySamples(.bodyFatPercentage, unit: .percent(), in: interval)
        async let waist = quantitySamples(.waistCircumference, unit: .meterUnit(with: .centi), in: interval)
        return [.weight: (try? await weight) ?? [],
                .bodyFat: ((try? await fat) ?? []).map { ChartPoint(date: $0.date, value: $0.value * 100) },
                .waist: (try? await waist) ?? []]
    }

    func age() -> Int? {
        guard let components = try? store.dateOfBirthComponents(),
              let birthday = Calendar.current.date(from: components) else { return nil }
        return Calendar.current.dateComponents([.year], from: birthday, to: .now).year
    }

    // MARK: Snapshot

    func snapshot(for range: TimeRange, now: Date = .now) async -> HealthSnapshot {
        let interval = range.interval(now: now)
        let ninetyDaysAgo = Calendar.current.date(byAdding: .day, value: -90, to: now) ?? interval.start
        let vo2Interval = DateInterval(start: min(interval.start, ninetyDaysAgo), end: interval.end)

        async let stepsResult = statistics(.stepCount, unit: .count(), options: .cumulativeSum, range: range, now: now)
        async let energyResult = statistics(.activeEnergyBurned, unit: .kilocalorie(), options: .cumulativeSum, range: range, now: now)
        async let exerciseResult = statistics(.appleExerciseTime, unit: .minute(), options: .cumulativeSum, range: range, now: now)
        async let distanceResult = statistics(.distanceWalkingRunning, unit: .meterUnit(with: .kilo), options: .cumulativeSum, range: range, now: now)
        async let heartResult = rangeStatistics(.heartRate, unit: .bpm, range: range, now: now)
        async let restingResult = statistics(.restingHeartRate, unit: .bpm, options: .discreteAverage, range: range, now: now)
        async let hrvResult = statistics(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), options: .discreteAverage, range: range, now: now)
        async let walkingResult = statistics(.walkingHeartRateAverage, unit: .bpm, options: .discreteAverage, range: range, now: now)
        async let vo2Result = quantitySamples(.vo2Max, unit: .vo2Max, in: vo2Interval)
        async let sleepResult = sleepNights(in: interval)
        async let workoutResult = workoutSummaries(in: interval)
        async let activityResult = activitySummaries(in: interval)

        var s = HealthSnapshot(range: range, interval: interval)
        s.steps = (try? await stepsResult) ?? []
        s.activeEnergy = (try? await energyResult) ?? []
        s.exerciseMinutes = (try? await exerciseResult) ?? []
        s.distance = (try? await distanceResult) ?? []
        s.heartRate = (try? await heartResult) ?? []
        s.restingHeartRate = (try? await restingResult) ?? []
        s.hrv = (try? await hrvResult) ?? []
        s.walkingHeartRate = (try? await walkingResult) ?? []
        s.vo2Max = (try? await vo2Result) ?? []
        s.sleep = (try? await sleepResult) ?? []
        s.workouts = (try? await workoutResult) ?? []
        s.activity = (try? await activityResult) ?? []
        return s
    }

    // MARK: Statistics

    private func collection(_ id: HKQuantityTypeIdentifier, options: HKStatisticsOptions, range: TimeRange, now: Date) async throws -> (HKStatisticsCollection, DateInterval) {
        let interval = range.interval(now: now)
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let result: HKStatisticsCollection = try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: HKQuantityType(id),
                quantitySamplePredicate: predicate,
                options: options,
                anchorDate: interval.start,
                intervalComponents: range.bucket
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let collection {
                    continuation.resume(returning: collection)
                } else {
                    continuation.resume(throwing: HealthDataError.noData)
                }
            }
            store.execute(query)
        }
        return (result, interval)
    }

    /// One value per calendar day.
    func daily(_ id: HKQuantityTypeIdentifier, unit: HKUnit, sum: Bool, in interval: DateInterval) async throws -> [Date: Double] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(quantityType: HKQuantityType(id), quantitySamplePredicate: predicate,
                                                    options: sum ? .cumulativeSum : .discreteAverage,
                                                    anchorDate: interval.start, intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, collection, error in
                guard let collection else { return continuation.resume(throwing: error ?? HealthDataError.noData) }
                var out: [Date: Double] = [:]
                collection.enumerateStatistics(from: interval.start, to: interval.end) { item, _ in
                    if let q = sum ? item.sumQuantity() : item.averageQuantity() {
                        out[Calendar.current.startOfDay(for: item.startDate)] = q.doubleValue(for: unit)
                    }
                }
                continuation.resume(returning: out)
            }
            store.execute(query)
        }
    }

    /// Totals (sum) or averages per bucket. Long ranges show daily averages.
    func statistics(_ id: HKQuantityTypeIdentifier, unit: HKUnit, options: HKStatisticsOptions, range: TimeRange, now: Date = .now) async throws -> [ChartPoint] {
        let (stats, interval) = try await collection(id, options: options, range: range, now: now)
        let cumulative = options.contains(.cumulativeSum)
        let calendar = Calendar.current
        var points: [ChartPoint] = []
        stats.enumerateStatistics(from: interval.start, to: interval.end) { item, _ in
            guard item.startDate <= now else { return }
            let quantity = cumulative ? item.sumQuantity() : item.averageQuantity()
            if let quantity {
                var value = quantity.doubleValue(for: unit)
                if cumulative && range.showsDailyAverage {
                    let end = min(item.endDate, now)
                    let days = max(1, calendar.dateComponents([.day], from: item.startDate, to: end).day ?? 1)
                    value /= Double(days)
                }
                points.append(ChartPoint(date: item.startDate, value: value))
            } else if cumulative {
                points.append(ChartPoint(date: item.startDate, value: 0))
            }
        }
        return points
    }

    /// Min, max and average heart rate per bucket.
    func rangeStatistics(_ id: HKQuantityTypeIdentifier, unit: HKUnit, range: TimeRange, now: Date = .now) async throws -> [RangePoint] {
        let (stats, interval) = try await collection(id, options: [.discreteMin, .discreteMax, .discreteAverage], range: range, now: now)
        var points: [RangePoint] = []
        stats.enumerateStatistics(from: interval.start, to: interval.end) { item, _ in
            guard let low = item.minimumQuantity(), let high = item.maximumQuantity(), let avg = item.averageQuantity() else { return }
            points.append(RangePoint(date: item.startDate,
                                     min: low.doubleValue(for: unit),
                                     max: high.doubleValue(for: unit),
                                     average: avg.doubleValue(for: unit)))
        }
        return points
    }

    // MARK: Samples

    private func samples(_ type: HKSampleType, predicate: NSPredicate?, ascending: Bool = true, limit: Int = HKObjectQueryNoLimit) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: ascending)
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: [sort]) { _, results, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: results ?? [])
                }
            }
            store.execute(query)
        }
    }

    func quantitySamples(_ id: HKQuantityTypeIdentifier, unit: HKUnit, in interval: DateInterval) async throws -> [ChartPoint] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: [])
        let results = try await samples(HKQuantityType(id), predicate: predicate)
        return results.compactMap { $0 as? HKQuantitySample }.map {
            ChartPoint(date: $0.startDate, value: $0.quantity.doubleValue(for: unit))
        }
    }

    func heartRate(from start: Date, to end: Date) async throws -> [HeartRateSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let results = try await samples(HKQuantityType(.heartRate), predicate: predicate)
        return results.compactMap { $0 as? HKQuantitySample }.map {
            HeartRateSample(date: $0.startDate, bpm: $0.quantity.doubleValue(for: .bpm))
        }
    }

    func sleepNights(in interval: DateInterval) async throws -> [SleepNight] {
        // Start the evening before, so the first night is complete.
        let start = interval.start.addingTimeInterval(-6 * 3600)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: interval.end, options: [])
        let results = try await samples(HKCategoryType(.sleepAnalysis), predicate: predicate)
        let items: [SourcedSegment] = results.compactMap { raw in
            guard let sample = raw as? HKCategorySample,
                  let stage = SleepStage(healthKitValue: sample.value) else { return nil }
            return SourcedSegment(source: sample.sourceRevision.source.bundleIdentifier,
                                  segment: SleepSegment(stage: stage, start: sample.startDate, end: sample.endDate))
        }
        return SleepAnalyzer.nights(from: items, in: interval)
    }

    func workoutSummaries(in interval: DateInterval) async throws -> [WorkoutSummary] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: [])
        let results = try await samples(HKObjectType.workoutType(), predicate: predicate, ascending: false)
        let distanceTypes = [HKQuantityType(.distanceCycling), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceSwimming)]
        return results.compactMap { $0 as? HKWorkout }.map { workout in
            let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            var distance: Double?
            for type in distanceTypes {
                if let km = workout.statistics(for: type)?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)), km > 0 {
                    distance = km
                    break
                }
            }
            let heart = workout.statistics(for: HKQuantityType(.heartRate))
            return WorkoutSummary(
                id: workout.uuid,
                activityType: workout.workoutActivityType,
                start: workout.startDate,
                end: workout.endDate,
                duration: workout.duration,
                energy: energy,
                distance: distance,
                averageHeartRate: heart?.averageQuantity()?.doubleValue(for: .bpm),
                maxHeartRate: heart?.maximumQuantity()?.doubleValue(for: .bpm)
            )
        }
    }

    func activitySummaries(in interval: DateInterval) async throws -> [ActivityDay] {
        let calendar = Calendar.current
        var start = calendar.dateComponents([.era, .year, .month, .day], from: interval.start)
        start.calendar = calendar
        var end = calendar.dateComponents([.era, .year, .month, .day], from: interval.end.addingTimeInterval(-1))
        end.calendar = calendar
        let predicate = HKQuery.predicate(forActivitySummariesBetweenStart: start, end: end)

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKActivitySummaryQuery(predicate: predicate) { _, summaries, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let days: [ActivityDay] = (summaries ?? []).compactMap { summary in
                    var components = summary.dateComponents(for: calendar)
                    components.calendar = calendar
                    guard let date = calendar.date(from: components) else { return nil }
                    let exerciseGoal = summary.appleExerciseTimeGoal.doubleValue(for: .minute())
                    let standGoal = summary.appleStandHoursGoal.doubleValue(for: .count())
                    return ActivityDay(
                        date: date,
                        move: summary.activeEnergyBurned.doubleValue(for: .kilocalorie()),
                        moveGoal: summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()),
                        exercise: summary.appleExerciseTime.doubleValue(for: .minute()),
                        exerciseGoal: exerciseGoal > 0 ? exerciseGoal : 30,
                        stand: summary.appleStandHours.doubleValue(for: .count()),
                        standGoal: standGoal > 0 ? standGoal : 12
                    )
                }
                continuation.resume(returning: days.sorted { $0.date < $1.date })
            }
            store.execute(query)
        }
    }
}
