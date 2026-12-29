import Foundation

/// Everything known about one day, so different metrics can be compared.
struct DayRecord: Identifiable, Equatable {
    struct Session: Equatable { let type: String; let minutes: Double; let effort: Double; let endHour: Double }

    let date: Date
    var steps: Double?
    var exercise: Double?
    var resting: Double?
    var hrv: Double?
    /// The night you woke up from on this day.
    var sleep: Double?
    var deepRemShare: Double?
    /// Hours after 6 PM the evening before, so midnight is 6.
    var bedtime: Double?
    var sessions: [Session] = []
    /// Hour of the last meal logged, 0–24.
    var lastMeal: Double?

    var id: Date { date }
    var effort: Double { sessions.reduce(0) { $0 + $1.effort } }

    /// Minutes weighted by how high your heart rate was between resting and maximum.
    static func effort(minutes: Double, averageHR: Double?, resting: Double?, maxHR: Int) -> Double {
        let rest = resting ?? 60
        guard let averageHR, Double(maxHR) > rest + 20 else { return minutes * 0.5 }
        return minutes * min(1, max(0.1, (averageHR - rest) / (Double(maxHR) - rest)))
    }
}

enum Metric: String, CaseIterable, Identifiable {
    case sleep, hrv, resting, effort, steps, deepRem
    var id: String { rawValue }

    var name: String {
        switch self {
        case .sleep: "Sleep"
        case .hrv: "HRV"
        case .resting: "Resting heart rate"
        case .effort: "Training effort"
        case .steps: "Steps"
        case .deepRem: "Deep and REM share"
        }
    }

    /// nil when neither direction is better on its own.
    var higherIsBetter: Bool? {
        switch self {
        case .sleep, .hrv, .steps, .deepRem: true
        case .resting: false
        case .effort: nil
        }
    }

    func value(_ d: DayRecord) -> Double? {
        switch self {
        case .sleep: d.sleep
        case .hrv: d.hrv
        case .resting: d.resting
        case .effort: d.effort
        case .steps: d.steps
        case .deepRem: d.deepRemShare
        }
    }

    func text(_ v: Double) -> String {
        switch self {
        case .sleep: Fmt.duration(v * 3600)
        case .hrv: "\(Fmt.number(v)) ms"
        case .resting: "\(Fmt.number(v)) bpm"
        case .effort: "\(Fmt.number(v)) points"
        case .steps: "\(Fmt.number(v)) steps"
        case .deepRem: "\(Fmt.number(v * 100))%"
        }
    }

    func difference(_ v: Double) -> String {
        switch self {
        case .deepRem: "\(Fmt.number(abs(v) * 100)) points"
        case .hrv, .resting: text(abs(v)).replacingOccurrences(of: Fmt.number(abs(v)), with: Fmt.number(abs(v), digits: abs(v) < 3 ? 1 : 0))
        default: text(abs(v))
        }
    }
}

enum Stats {
    static func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }

    static func deviation(_ v: [Double]) -> Double? {
        guard v.count > 1, let m = mean(v) else { return nil }
        return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count - 1)).squareRoot()
    }

    /// Welch's t: how large a difference is compared with the day-to-day noise.
    static func welch(_ a: [Double], _ b: [Double]) -> Double? {
        guard let ma = mean(a), let mb = mean(b), let sa = deviation(a), let sb = deviation(b) else { return nil }
        let error = (sa * sa / Double(a.count) + sb * sb / Double(b.count)).squareRoot()
        return error > 0 ? (ma - mb) / error : nil
    }
}
