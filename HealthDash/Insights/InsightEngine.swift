import Foundation

struct Readiness: Equatable {
    struct Part: Identifiable, Equatable {
        let metric: Metric
        let today: Double
        let normal: Double
        /// Positive helps, negative hurts; about -1...1.
        let push: Double
        var id: String { metric.rawValue }
    }
    /// 0–100, where 50 is your own normal.
    let score: Int
    let parts: [Part]

    var headline: String {
        switch score {
        case ..<35: "Well below your normal"
        case ..<45: "A little below your normal"
        case ...55: "About your normal"
        case ...65: "A little above your normal"
        default: "Well above your normal"
        }
    }

    var advice: String {
        guard let worst = parts.min(by: { $0.push < $1.push }), let best = parts.max(by: { $0.push < $1.push }) else { return "" }
        if score < 45 { return "\(worst.metric.name) is pulling it down most. A lighter day would fit." }
        if score > 55 { return "\(best.metric.name) is helping most. A good day for something hard, if you feel like it." }
        return "Nothing stands out. Train as planned."
    }
}

/// A difference between two kinds of days that is bigger than chance would easily explain.
struct Discovery: Identifiable, Equatable {
    struct Group: Equatable { let label: String; let values: [Double]; let mean: Double }
    let id: String
    let title: String
    let metric: Metric
    let a: Group
    let b: Group
    let strength: Double
    let suggestion: String
    var isStrong: Bool { strength >= 4 }
}

struct WeekStory: Equatable {
    struct Line: Identifiable, Equatable { let symbol: String; let title: String; let text: String; var id: String { title } }
    let lines: [Line]
}

struct TrainingLoad: Equatable {
    struct Point: Identifiable, Equatable { let date: Date; let week: Double; let usual: Double; var id: Date { date } }
    let points: [Point]
    var ratio: Double? { points.last.flatMap { $0.usual > 1 ? $0.week / $0.usual : nil } }
}

struct Analysis: Equatable {
    var days: [DayRecord] = []
    var readiness: Readiness?
    var discoveries: [Discovery] = []
    var checked = 0
    var story: WeekStory?
    var load = TrainingLoad(points: [])
}

enum InsightEngine {
    /// `days` must be one record per calendar day, oldest first, ending today.
    static func analyze(_ days: [DayRecord], calendar: Calendar = .current) -> Analysis {
        let found = discoveries(days, calendar: calendar)
        return Analysis(days: days, readiness: readiness(days), discoveries: found.shown, checked: found.checked,
                        story: story(days, best: found.shown.first), load: load(days))
    }

    // MARK: Readiness

    static func readiness(_ days: [DayRecord]) -> Readiness? {
        guard let today = days.last else { return nil }
        let before = days.dropLast().suffix(60)
        var parts: [Readiness.Part] = [], total = 0.0, weights = 0.0

        func add(_ metric: Metric, _ value: Double?, _ history: [Double], weight: Double, sign: Double) {
            guard let value, history.count >= 14, let mean = Stats.mean(history), let sd = Stats.deviation(history), sd > 0 else { return }
            let push = max(-1, min(1, sign * (value - mean) / sd / 2))
            parts.append(.init(metric: metric, today: value, normal: mean, push: push))
            total += push * weight
            weights += weight
        }
        add(.hrv, today.hrv, before.compactMap(\.hrv), weight: 0.35, sign: 1)
        add(.sleep, today.sleep, before.compactMap(\.sleep), weight: 0.30, sign: 1)
        add(.resting, today.resting, before.compactMap(\.resting), weight: 0.25, sign: -1)
        guard parts.count >= 2 else { return nil }   // one number isn't a picture of the day
        let recent = Array(before.suffix(2)).map(\.effort)
        if before.contains(where: { $0.effort > 0 }), let load = Stats.mean(recent) {
            let pairs = zip(before, before.dropFirst()).map { ($0.effort + $1.effort) / 2 }
            add(.effort, load, pairs, weight: 0.10, sign: -1)
        }
        return Readiness(score: Int((50 + 50 * total / weights).rounded()), parts: parts)
    }

    // MARK: Discoveries

    private struct Idea {
        let id: String
        let metric: Metric
        /// 0 compares the same day, 1 looks at the day after.
        let lag: Int
        let a: String
        let b: String
        /// true for the first group, false for the second, nil to leave the day out.
        let split: (DayRecord) -> Bool?
        let title: (_ higher: Bool, _ difference: String) -> String
        let suggestion: (_ higher: Bool) -> String
    }

    static func discoveries(_ all: [DayRecord], calendar: Calendar = .current) -> (shown: [Discovery], checked: Int) {
        let days = Array(all.dropLast())   // today isn't finished
        var checked = 0
        var out: [Discovery] = []
        for idea in ideas(days, calendar: calendar) {
            let raw = days.map { idea.metric.value($0) }
            guard let overall = Stats.mean(raw.compactMap { $0 }) else { continue }
            var a: [Double] = [], b: [Double] = []
            for i in days.indices where i + idea.lag < days.count {
                let j = i + idea.lag
                guard let group = idea.split(days[i]), let value = raw[j] else { continue }
                // Compare with the weeks around that day, so slow changes in fitness or season don't fake a pattern.
                let near = (max(0, j - 14)...min(days.count - 1, j + 14)).filter { $0 != j }.compactMap { raw[$0] }
                guard near.count >= 8, let local = Stats.mean(near) else { continue }
                if group { a.append(overall + value - local) } else { b.append(overall + value - local) }
            }
            guard a.count >= 10, b.count >= 10 else { continue }
            checked += 1
            guard let t = Stats.welch(a, b), let ma = Stats.mean(a), let mb = Stats.mean(b), let sd = Stats.deviation(a + b), sd > 0 else { continue }
            // Many ideas are tried, so the bar is well above the usual 2, and tiny effects are dropped.
            guard abs(t) >= 3, abs(ma - mb) / sd >= 0.35 else { continue }
            let higher = ma > mb
            out.append(Discovery(id: idea.id, title: idea.title(higher, idea.metric.difference(ma - mb)), metric: idea.metric,
                                 a: .init(label: idea.a, values: a, mean: ma), b: .init(label: idea.b, values: b, mean: mb),
                                 strength: abs(t), suggestion: idea.suggestion(higher)))
        }
        // The best of each kind of cause first, so one habit doesn't fill the list.
        var causes = Set<String>()
        let sorted = out.sorted { $0.strength > $1.strength }
        let first = sorted.filter { causes.insert($0.a.label).inserted }
        return (Array(first.prefix(5)), checked)
    }

    private static func ideas(_ days: [DayRecord], calendar: Calendar) -> [Idea] {
        func word(_ higher: Bool) -> String { higher ? "higher" : "lower" }
        let shortNight: (DayRecord) -> Bool? = { d in d.sleep.flatMap { $0 < 6.5 ? true : $0 >= 7 ? false : nil } }
        let efforts = days.map(\.effort).filter { $0 > 0 }.sorted()
        let hardLine = efforts.isEmpty ? .infinity : efforts[efforts.count * 2 / 3]
        let hard: (DayRecord) -> Bool? = { $0.effort >= hardLine ? true : $0.effort == 0 ? false : nil }
        let lateBed: (DayRecord) -> Bool? = { d in d.bedtime.map { $0 >= 6 } }
        let evening: (DayRecord) -> Bool? = { d in d.sessions.map(\.endHour).max().map { $0 >= 19.5 } }
        let lateMeal: (DayRecord) -> Bool? = { d in d.lastMeal.map { $0 >= 21 } }
        let weekend: (DayRecord) -> Bool? = { calendar.isDateInWeekend($0.date) }
        let steps = days.compactMap(\.steps).sorted()
        let busyLine = steps.isEmpty ? .infinity : steps[steps.count * 2 / 3]
        let busy: (DayRecord) -> Bool? = { d in d.steps.map { $0 >= busyLine } }

        var list: [Idea] = [
            Idea(id: "short-hrv", metric: .hrv, lag: 0, a: "Under 6h 30m", b: "7h or more", split: shortNight,
                 title: { "Your HRV is \($1) \(word($0)) after a short night" },
                 suggestion: { $0 ? "Unusual, so watch whether it lasts." : "Before a big match or hard session, protect the night before." }),
            Idea(id: "short-rhr", metric: .resting, lag: 0, a: "Under 6h 30m", b: "7h or more", split: shortNight,
                 title: { "Your resting heart rate is \($1) \(word($0)) after a short night" },
                 suggestion: { $0 ? "Expect easy efforts to feel harder that day." : "Unusual, so watch whether it lasts." }),
            Idea(id: "short-steps", metric: .steps, lag: 0, a: "Under 6h 30m", b: "7h or more", split: shortNight,
                 title: { "You take \($1.replacingOccurrences(of: " steps", with: "")) \($0 ? "more" : "fewer") steps after a short night" },
                 suggestion: { $0 ? "Moving more may be how you stay awake." : "Plan a walk on tired days, before the day decides for you." }),
            Idea(id: "late-sleep", metric: .sleep, lag: 0, a: "Bed after midnight", b: "Bed before midnight", split: lateBed,
                 title: { "You sleep \($1) \($0 ? "longer" : "less") when you go to bed after midnight" },
                 suggestion: { $0 ? "You make up for late nights in the morning." : "You don't make the time up in the morning. An earlier night is the fix." }),
            Idea(id: "late-deep", metric: .deepRem, lag: 0, a: "Bed after midnight ", b: "Bed before midnight", split: lateBed,
                 title: { "Deep and REM sleep is \($1) \(word($0)) when you go to bed after midnight" },
                 suggestion: { $0 ? "Late nights aren't costing you sleep quality." : "Try a fixed bedtime for two weeks and see if this closes." }),
            Idea(id: "hard-hrv", metric: .hrv, lag: 1, a: "After a hard day", b: "After a rest day", split: hard,
                 title: { "Your HRV is \($1) \(word($0)) the day after hard training" },
                 suggestion: { $0 ? "You recover well from hard days." : "Put an easy day after your hardest one." }),
            Idea(id: "hard-rhr", metric: .resting, lag: 1, a: "After a hard day ", b: "After a rest day", split: hard,
                 title: { "Your resting heart rate is \($1) \(word($0)) the day after hard training" },
                 suggestion: { $0 ? "Give it a day to settle before the next hard one." : "You recover well from hard days." }),
            Idea(id: "hard-sleep", metric: .sleep, lag: 1, a: "Night after a hard day", b: "Night after a rest day", split: hard,
                 title: { "You sleep \($1) \($0 ? "longer" : "less") the night after hard training" },
                 suggestion: { $0 ? "Training helps you sleep. Use it when nights are poor." : "Try finishing hard sessions earlier in the day." }),
            Idea(id: "evening-sleep", metric: .sleep, lag: 1, a: "Trained in the evening", b: "Trained earlier", split: evening,
                 title: { "You sleep \($1) \($0 ? "longer" : "less") after evening workouts" },
                 suggestion: { $0 ? "Evening training suits you." : "Move one evening session earlier and compare." }),
            Idea(id: "meal-rhr", metric: .resting, lag: 1, a: "Ate after 9 PM", b: "Last meal before 9 PM", split: lateMeal,
                 title: { "Your resting heart rate is \($1) \(word($0)) after a late dinner" },
                 suggestion: { $0 ? "Try dinner before 9 PM on nights before training." : "Late dinners don't seem to bother you." }),
            Idea(id: "meal-sleep", metric: .sleep, lag: 1, a: "Ate after 9 PM ", b: "Last meal before 9 PM", split: lateMeal,
                 title: { "You sleep \($1) \($0 ? "longer" : "less") after a late dinner" },
                 suggestion: { $0 ? "Late dinners don't seem to bother you." : "Try dinner before 9 PM for two weeks." }),
            Idea(id: "busy-deep", metric: .deepRem, lag: 1, a: "After your most active days", b: "After other days", split: busy,
                 title: { "Deep and REM sleep is \($1) \(word($0)) after your most active days" },
                 suggestion: { $0 ? "On restless weeks, add an evening walk." : "Leave time to wind down after big days." }),
            Idea(id: "weekend-steps", metric: .steps, lag: 0, a: "Weekends", b: "Weekdays", split: weekend,
                 title: { "You take \($1.replacingOccurrences(of: " steps", with: "")) \($0 ? "more" : "fewer") steps on weekends" },
                 suggestion: { $0 ? "Weekdays are where the easy gains are. One short walk a day adds up." : "Your week carries you. Plan one outing each weekend." }),
            Idea(id: "weekend-sleep", metric: .sleep, lag: 0, a: "Weekends ", b: "Weekdays", split: weekend,
                 title: { "You sleep \($1) \($0 ? "longer" : "less") on weekends" },
                 suggestion: { $0 ? "That's often a sign of being short on sleep in the week." : "Weekends are costing you sleep." })
        ]
        // Your own sports, each against days without training.
        let types = Dictionary(grouping: days.flatMap { d in Set(d.sessions.map(\.type)) }, by: { $0 }).mapValues(\.count)
        for type in types.filter({ $0.value >= 10 }).sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }).prefix(3).map(\.key) {
            let name = type.lowercased()
            list.append(Idea(id: "sport-\(name)", metric: .hrv, lag: 1, a: "After \(name)", b: "After a rest day",
                             split: { d in d.sessions.contains { $0.type == type } ? true : d.sessions.isEmpty ? false : nil },
                             title: { "Your HRV is \($1) \(word($0)) the day after \(name)" },
                             suggestion: { $0 ? "\(type) seems to leave you fresh." : "\(type) takes more out of you than it may feel. Keep the next day easy." }))
        }
        return list
    }

    // MARK: Week story

    static func story(_ all: [DayRecord], best: Discovery?) -> WeekStory? {
        let days = Array(all.dropLast())
        guard days.count >= 28 else { return nil }
        let week = days.suffix(7), before = days.dropLast(7).suffix(56)
        var lines: [WeekStory.Line] = []

        // A session only counts as a highlight if it really was the longest in a while.
        let sessions = week.flatMap { d in d.sessions.map { (d.date, $0) } }
        if let top = sessions.max(by: { $0.1.minutes < $1.1.minutes }), top.1.minutes >= 20 {
            let earlier = before.flatMap(\.sessions).filter { $0.type == top.1.type }.map(\.minutes).max()
            if let earlier, top.1.minutes > earlier {
                lines.append(.init(symbol: "star.fill", title: "Best moment",
                                   text: "\(top.0.formatted(.dateTime.weekday(.wide))): \(Fmt.duration(top.1.minutes * 60)) of \(top.1.type.lowercased()), your longest in over 8 weeks."))
            }
        }
        if lines.isEmpty, let top = week.filter({ $0.steps != nil }).max(by: { $0.steps! < $1.steps! }), let steps = top.steps {
            let past = before.compactMap(\.steps)
            let beaten = past.filter { $0 < steps }.count
            if past.count >= 20, Double(beaten) / Double(past.count) >= 0.9 {
                lines.append(.init(symbol: "star.fill", title: "Best moment",
                                   text: "\(top.date.formatted(.dateTime.weekday(.wide))): \(Fmt.number(steps)) steps, more than \(Fmt.number(Double(beaten) / Double(past.count) * 100))% of your days in the 8 weeks before."))
            }
        }

        let changes: [(metric: Metric, now: Double, usual: Double, z: Double)] = [Metric.sleep, .hrv, .resting, .steps].compactMap { m in
            let now = week.compactMap(m.value), past = before.compactMap(m.value)
            guard now.count >= 4, past.count >= 14, let a = Stats.mean(now), let b = Stats.mean(past), let sd = Stats.deviation(past), sd > 0 else { return nil }
            return (m, a, b, (a - b) / (sd / Double(now.count).squareRoot()))
        }
        let change = changes.max { abs($0.z) < abs($1.z) }
        if let c = change, abs(c.z) >= 2 {
            lines.append(.init(symbol: c.now > c.usual ? "arrow.up.right" : "arrow.down.right", title: "Biggest change",
                               text: "\(c.metric.name) averaged \(c.metric.text(c.now)), against your usual \(c.metric.text(c.usual))."))
        } else if !changes.isEmpty {
            lines.append(.init(symbol: "equal", title: "Biggest change", text: "None. Sleep, heart and steps all stayed within your usual range."))
        }
        if let best {
            lines.append(.init(symbol: "scope", title: "One thing to try", text: best.suggestion))
        }
        return lines.isEmpty ? nil : WeekStory(lines: lines)
    }

    // MARK: Training load

    static func load(_ all: [DayRecord], shown: Int = 84) -> TrainingLoad {
        let days = Array(all.dropLast())
        guard days.count >= 28, days.contains(where: { $0.effort > 0 }) else { return TrainingLoad(points: []) }
        let first = max(27, days.count - shown)
        return TrainingLoad(points: (first..<days.count).map { i in
            TrainingLoad.Point(date: days[i].date,
                               week: days[(i - 6)...i].reduce(0) { $0 + $1.effort },
                               usual: days[(i - 27)...i].reduce(0) { $0 + $1.effort } / 4)
        })
    }
}
