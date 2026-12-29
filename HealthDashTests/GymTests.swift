import Foundation
import HealthKit
import SwiftData
import Testing
@testable import HealthDash

private let day: TimeInterval = 86_400
private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func entry(_ name: String = "Bench press", daysAgo: Double, _ sets: [SetValue], muscle: Muscle = .chest, helpers: [Muscle] = []) -> LoggedExercise {
    LoggedExercise(sessionID: UUID(), date: now.addingTimeInterval(-daysAgo * day), name: name, primary: muscle, secondary: helpers, sets: sets)
}

struct GymMathTests {
    @Test func oneRepMax() {
        #expect(GymMath.oneRepMax(SetValue(reps: 1, weight: 100)) == 100)
        #expect(abs((GymMath.oneRepMax(SetValue(reps: 10, weight: 60)) ?? 0) - 80) < 0.001)
        #expect(GymMath.oneRepMax(SetValue(reps: 13, weight: 60)) == nil)
        #expect(GymMath.oneRepMax(SetValue(reps: 10, weight: 0)) == nil)
    }

    @Test func warmupsNeverCount() {
        let e = entry(daysAgo: 1, [SetValue(reps: 5, weight: 200, isWarmup: true), SetValue(reps: 5, weight: 50)])
        #expect(e.volume == 250)
        #expect(GymMath.records(in: [e]).first?.set.weight == 50)
        #expect(GymMath.muscleSets([e], from: .distantPast, to: now)[.chest] == 1)
    }

    @Test func recordsMustBeatEverythingBefore() {
        let log = [60.0, 65, 65, 62, 70].enumerated().map { entry(daysAgo: 50 - Double($0.offset), [SetValue(reps: 1, weight: $0.element)]) }
        #expect(GymMath.progress("Bench press", in: log.reversed()).points.map(\.isRecord) == [false, true, false, false, true])
    }

    @Test func bodyweightUsesReps() {
        let p = GymMath.progress("Pull-up", in: [entry("Pull-up", daysAgo: 2, [SetValue(reps: 8, weight: 0), SetValue(reps: 11, weight: 0)])])
        #expect(p.metric == .reps)
        #expect(p.best == 11)
    }

    @Test func helpersCountHalf() {
        let sets = GymMath.muscleSets([entry(daysAgo: 1, Array(repeating: SetValue(reps: 5, weight: 50), count: 3), helpers: [.triceps])], from: .distantPast, to: now)
        #expect(sets[.chest] == 3)
        #expect(sets[.triceps] == 1.5)
    }

    @Test func emptyWeeksStayVisible() {
        let log = [entry(daysAgo: 21, [SetValue(reps: 5, weight: 10)]), entry(daysAgo: 0, [SetValue(reps: 5, weight: 20)])]
        let weeks = GymMath.weeklyVolume(log, from: log[0].date, to: now)
        #expect(weeks.map(\.volume) == [50, 0, 0, 100])
    }

    @Test func typedNumbers() {
        #expect(GymMath.parseNumber("22,5") == 22.5)
        #expect(GymMath.parseNumber("22.5") == 22.5)
        #expect(GymMath.parseNumber("") == 0)
        #expect(GymMath.parseNumber("-5") == nil)
        #expect(GymMath.parseNumber("nan") == nil)
        #expect(GymMath.parseNumber("1.2.3") == nil)
    }
}

struct StrengthInsightTests {
    private func lifts(_ days: [Double], _ weight: Double) -> [LoggedExercise] { days.map { entry(daysAgo: $0, [SetValue(reps: 1, weight: weight)]) } }

    @Test func showsRealProgress() {
        let found = StrengthInsights.make(lifts([80, 70, 60], 100) + lifts([30, 20, 10], 110), now: now)
        #expect(found.first?.kind == .progress)
        #expect(found.first?.title == "Bench press is up 10%")
    }

    @Test func oneInsightOfEachKind() {
        let bench = lifts([80, 70, 60], 100) + lifts([30, 20, 10], 110)
        let squat = bench.map { LoggedExercise(sessionID: UUID(), date: $0.date, name: "Back squat", primary: .quads, sets: $0.sets) }
        #expect(StrengthInsights.make(bench + squat, now: now).count == 1)
    }

    @Test func thinEvidenceShowsNothing() {
        #expect(StrengthInsights.make(lifts([60], 100) + lifts([10], 120), now: now).isEmpty)
        #expect(StrengthInsights.make([], now: now).isEmpty)
    }

    @Test func noticesANeglectedMuscleButNotAHoliday() {
        let sets = Array(repeating: SetValue(reps: 20, weight: 50), count: 5)
        let old = stride(from: 16.0, to: 68, by: 7).map { entry("Leg curl", daysAgo: $0, sets, muscle: .hamstrings) }
        #expect(StrengthInsights.make(old, now: now).isEmpty)
        let training = old + [entry("Crunch", daysAgo: 3, sets, muscle: .abs)]
        #expect(StrengthInsights.make(training, now: now).map(\.kind) == [.neglected])
    }
}

struct WorkoutMatcherTests {
    private func workout(_ type: HKWorkoutActivityType = .traditionalStrengthTraining, id: UUID = UUID()) -> WorkoutSummary {
        WorkoutSummary(id: id, activityType: type, start: now, end: now.addingTimeInterval(3600), duration: 3600,
                       energy: nil, distance: nil, averageHeartRate: nil, maxHeartRate: nil)
    }
    private func log(start: TimeInterval = 0, workoutID: UUID? = nil, type: HKWorkoutActivityType? = nil) -> WorkoutMatcher.Log {
        .init(id: UUID(), start: now.addingTimeInterval(start), end: now.addingTimeInterval(start + 3000), workoutID: workoutID,
              workoutType: type.map { Int($0.rawValue) }, workoutStart: type == nil ? nil : now.addingTimeInterval(start))
    }

    @Test func exactIDWins() {
        let w = workout(), a = log(workoutID: w.id, type: .traditionalStrengthTraining)
        #expect(WorkoutMatcher.match(w, logs: [log(), a]) == .linked(a.id))
    }

    @Test func changedIDRelinks() {
        let a = log(workoutID: UUID(), type: .traditionalStrengthTraining)
        #expect(WorkoutMatcher.match(workout(), logs: [a]) == .relink(a.id))
        #expect(WorkoutMatcher.match(workout(.functionalStrengthTraining), logs: [a]) == .none)
    }

    @Test func twoCandidatesAsk() {
        let a = log(workoutID: UUID(), type: .traditionalStrengthTraining), b = log(workoutID: UUID(), type: .traditionalStrengthTraining)
        #expect(WorkoutMatcher.match(workout(), logs: [a, b]) == .ask([a.id, b.id]))
    }

    @Test func loneLogIsOfferedNotAssumed() {
        let near = log(start: 600), far = log(start: 4 * 3600)
        #expect(WorkoutMatcher.match(workout(), logs: [near, far]) == .ask([near.id]))
        #expect(WorkoutMatcher.match(workout(.cricket), logs: [near]) == .none)
    }
}

@MainActor
struct GymLibraryTests {
    @Test func finishDropsUntickedAndBlankSets() throws {
        let container = try JournalDatabase.inMemory()   // must outlive its context
        defer { withExtendedLifetime(container) {} }
        let context = container.mainContext
        let s = GymLibrary.newSession(in: context)
        let e = GymLibrary.add("Bench press", muscle: .chest, to: s, history: [], in: context)
        GymLibrary.addSet(to: e, in: context)
        GymLibrary.addSet(to: e, in: context)
        let sets = e.orderedSets
        sets[0].reps = 5; sets[0].weight = 60; sets[0].isDone = true
        sets[1].reps = 5
        #expect(GymLibrary.finish(s, in: context))
        #expect(s.logged.flatMap(\.sets) == [SetValue(reps: 5, weight: 60)])

        let next = GymLibrary.newSession(in: context)
        next.start = s.start.addingTimeInterval(day)
        let copy = GymLibrary.add("Bench press", muscle: .chest, to: next, history: [s], in: context)
        #expect(copy.orderedSets.map(\.value) == [SetValue(reps: 5, weight: 60)])
        #expect(next.logged.isEmpty)
        #expect(!GymLibrary.finish(next, in: context))   // nothing ticked
        #expect(try context.fetchCount(FetchDescriptor<GymSession>()) == 1)
    }
}
