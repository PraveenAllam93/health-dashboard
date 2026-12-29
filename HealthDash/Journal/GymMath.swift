import Foundation

struct SetValue: Hashable {
    let reps: Int
    let weight: Double
    var isWarmup = false
}

/// One exercise from one finished session, detached from the database.
struct LoggedExercise: Hashable {
    let sessionID: UUID
    let date: Date
    let name: String
    let primary: Muscle
    var secondary: [Muscle] = []
    let sets: [SetValue]

    var workingSets: [SetValue] { sets.filter { !$0.isWarmup && $0.reps > 0 } }
    var volume: Double { workingSets.reduce(0) { $0 + Double($1.reps) * $1.weight } }
}

struct ProgressPoint: Identifiable, Hashable {
    let date: Date
    let value: Double
    let isRecord: Bool
    var id: Date { date }
}

struct ExerciseProgress {
    enum Metric { case oneRepMax, reps }
    let name: String
    let metric: Metric
    let points: [ProgressPoint]

    var unit: String { metric == .oneRepMax ? "kg" : "reps" }
    var best: Double { points.map(\.value).max() ?? 0 }
}

struct WeekVolume: Identifiable, Hashable {
    let week: Date
    let volume: Double
    let sets: Int
    var id: Date { week }
}

struct PersonalRecord: Identifiable, Hashable {
    let name: String
    let set: SetValue
    let date: Date
    var id: String { name }
}

enum GymMath {
    /// Epley estimate. Above 12 reps it stops being meaningful, so it returns nil.
    static func oneRepMax(_ set: SetValue) -> Double? {
        guard set.weight > 0, (1...12).contains(set.reps) else { return nil }
        return set.reps == 1 ? set.weight : set.weight * (1 + Double(set.reps) / 30)
    }

    static func bestOneRepMax(_ sets: [SetValue]) -> Double? {
        sets.filter { !$0.isWarmup }.compactMap(oneRepMax).max()
    }

    /// One point per session. A record beats every earlier session; the first session is only a starting point.
    static func progress(_ name: String, in log: [LoggedExercise]) -> ExerciseProgress {
        let entries = log.filter { $0.name == name && !$0.workingSets.isEmpty }
        let weighted = entries.contains { bestOneRepMax($0.sets) != nil }
        var bySession: [UUID: (date: Date, value: Double)] = [:]
        for e in entries {
            let value = weighted ? bestOneRepMax(e.sets) : e.workingSets.map { Double($0.reps) }.max()
            guard let value else { continue }
            bySession[e.sessionID] = (e.date, max(value, bySession[e.sessionID]?.value ?? 0))
        }
        var best: Double?
        let points = bySession.values.sorted { $0.date < $1.date }.map { item in
            let record = best.map { item.value > $0 + 0.001 } ?? false
            best = max(best ?? 0, item.value)
            return ProgressPoint(date: item.date, value: item.value, isRecord: record)
        }
        return ExerciseProgress(name: name, metric: weighted ? .oneRepMax : .reps, points: points)
    }

    /// Heaviest set for each exercise; more reps wins a tie.
    static func records(in log: [LoggedExercise]) -> [PersonalRecord] {
        var best: [String: PersonalRecord] = [:]
        for e in log.sorted(by: { $0.date < $1.date }) {
            for set in e.workingSets {
                if let old = best[e.name]?.set, (old.weight, old.reps) >= (set.weight, set.reps) { continue }
                best[e.name] = PersonalRecord(name: e.name, set: set, date: e.date)
            }
        }
        return best.values.sorted { ($0.date, $1.name) > ($1.date, $0.name) }
    }

    /// Includes empty weeks, so gaps in training stay visible.
    static func weeklyVolume(_ log: [LoggedExercise], from: Date, to: Date, calendar: Calendar = .current) -> [WeekVolume] {
        guard var week = calendar.dateInterval(of: .weekOfYear, for: from)?.start else { return [] }
        let groups = Dictionary(grouping: log) { calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
        var out: [WeekVolume] = []
        while week <= to {
            let items = groups[week] ?? []
            out.append(WeekVolume(week: week, volume: items.reduce(0) { $0 + $1.volume },
                                  sets: items.reduce(0) { $0 + $1.workingSets.count }))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        return out
    }

    /// A set counts 1 for its main muscle and ½ for each helper.
    static func muscleSets(_ log: [LoggedExercise], from: Date, to: Date) -> [Muscle: Double] {
        var out: [Muscle: Double] = [:]
        for e in log where e.date >= from && e.date <= to {
            let n = Double(e.workingSets.count)
            out[e.primary, default: 0] += n
            for m in e.secondary { out[m, default: 0] += n / 2 }
        }
        return out
    }

    /// Reads what you type, with either a dot or a comma.
    static func parseNumber(_ text: String) -> Double? {
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if clean.isEmpty { return 0 }
        guard let v = Double(clean), v.isFinite, v >= 0 else { return nil }
        return v
    }

    static func weightText(_ kg: Double) -> String {
        kg.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    static func setText(_ s: SetValue) -> String {
        s.weight > 0 ? "\(weightText(s.weight)) kg × \(s.reps)" : "\(s.reps) reps"
    }
}

/// An insight must say what changed, against what, and what to try. Thin evidence shows nothing.
struct StrengthInsight: Identifiable, Hashable {
    enum Kind { case progress, plateau, neglected }
    let kind: Kind
    let title: String
    let detail: String
    let suggestion: String
    let exercise: String?
    let score: Double
    var id: String { title }
}

enum StrengthInsights {
    static func make(_ log: [LoggedExercise], now: Date = .now, calendar: Calendar = .current) -> [StrengthInsight] {
        var out: [StrengthInsight] = []
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? now }

        for name in Set(log.map(\.name)) {
            let p = progress(name, log)
            let recent = p.points.filter { $0.date > ago(42) && $0.date <= now }
            let before = p.points.filter { $0.date > ago(84) && $0.date <= ago(42) }
            guard p.metric == .oneRepMax, recent.count >= 3, before.count >= 3,
                  let a = Summaries.average(before.map(\.value)), let b = Summaries.average(recent.map(\.value)), a > 0 else { continue }
            let change = (b - a) / a * 100
            let evidence = "Estimated max averages \(Fmt.number(b, digits: 1)) kg over your last 6 weeks (\(recent.count) sessions), against \(Fmt.number(a, digits: 1)) kg in the 6 weeks before (\(before.count))."
            if change >= 2.5 {
                out.append(.init(kind: .progress, title: "\(name) is up \(Fmt.number(change))%", detail: evidence,
                                 suggestion: "It's working. Keep the plan and add weight in small steps.", exercise: name, score: change))
            } else if abs(change) < 1 || change <= -2.5 {
                let title = change <= -2.5 ? "\(name) is down \(Fmt.number(abs(change)))%" : "\(name) has levelled off"
                out.append(.init(kind: .plateau, title: title, detail: evidence,
                                 suggestion: "Try a different rep range for a few weeks, or an easier week first.", exercise: name, score: 2 + abs(change)))
            }
        }

        let recent = GymMath.muscleSets(log, from: ago(14), to: now)
        let before = GymMath.muscleSets(log, from: ago(70), to: ago(14))
        // Only compare when you've trained lately; a holiday isn't a neglected muscle.
        if !recent.isEmpty {
            for (muscle, sets) in before {
                let usual = sets / 4   // 8 weeks, shown as a two-week amount
                let current = recent[muscle] ?? 0
                guard usual >= 6, current < usual * 0.4 else { continue }
                out.append(.init(kind: .neglected, title: "\(muscle.name) got less work lately",
                                 detail: "\(Fmt.number(current, digits: 0)) sets in the last 2 weeks. Over the 8 weeks before, you averaged \(Fmt.number(usual, digits: 0)) every 2 weeks.",
                                 suggestion: "Add a \(muscle.name.lowercased()) exercise to your next session.",
                                 exercise: nil, score: (1 - current / usual) * 10))
            }
        }
        // The strongest of each kind, so the card never repeats the same advice.
        var kinds = Set<StrengthInsight.Kind>()
        return out.sorted { ($0.score, $1.title) > ($1.score, $0.title) }.filter { kinds.insert($0.kind).inserted }
    }

    private static func progress(_ name: String, _ log: [LoggedExercise]) -> ExerciseProgress { GymMath.progress(name, in: log) }
}

extension GymSession {
    /// Only finished sessions, and only sets you marked as done.
    var logged: [LoggedExercise] {
        guard isFinished else { return [] }
        return orderedExercises.map { e in
            LoggedExercise(sessionID: id, date: start, name: e.name, primary: e.muscle,
                           secondary: ExerciseCatalog.secondary(e.name),
                           sets: e.orderedSets.filter(\.isDone).map(\.value))
        }
    }
}

extension GymSet {
    var value: SetValue { SetValue(reps: reps, weight: weight, isWarmup: isWarmup) }
}
