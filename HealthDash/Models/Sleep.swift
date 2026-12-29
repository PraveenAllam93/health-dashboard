import Foundation
import SwiftUI

enum SleepStage: String, CaseIterable, Identifiable {
    case awake, rem, core, deep, unspecified

    var id: String { rawValue }

    var label: String {
        switch self {
        case .awake: return "Awake"
        case .rem: return "REM"
        case .core: return "Core"
        case .deep: return "Deep"
        case .unspecified: return "Asleep"
        }
    }

    var color: Color {
        switch self {
        case .awake: return Color(red: 1.00, green: 0.55, blue: 0.35)
        case .rem: return Color(red: 0.35, green: 0.80, blue: 1.00)
        case .core: return Color(red: 0.25, green: 0.50, blue: 1.00)
        case .deep: return Color(red: 0.38, green: 0.25, blue: 0.85)
        case .unspecified: return Color(red: 0.40, green: 0.60, blue: 0.95)
        }
    }

    var isAsleep: Bool { self != .awake }

    /// Order used for stacked bars (bottom to top).
    static let stackOrder: [SleepStage] = [.deep, .core, .rem, .unspecified]
    /// Order used for the hypnogram rows (top to bottom).
    static let hypnogramOrder: [SleepStage] = [.awake, .rem, .core, .deep]
}

struct SleepSegment: Identifiable, Hashable {
    let id = UUID()
    let stage: SleepStage
    let start: Date
    let end: Date
    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// One night, labelled with the day you woke up.
struct SleepNight: Identifiable {
    let id = UUID()
    let date: Date
    let segments: [SleepSegment]

    var bedtime: Date { segments.map(\.start).min() ?? date }
    var wakeTime: Date { segments.map(\.end).max() ?? date }

    func duration(_ stage: SleepStage) -> TimeInterval {
        segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.duration }
    }

    var asleep: TimeInterval {
        segments.filter { $0.stage.isAsleep }.reduce(0) { $0 + $1.duration }
    }

    var hasStages: Bool {
        segments.contains { $0.stage == .rem || $0.stage == .core || $0.stage == .deep }
    }

    /// Hours after 6 PM on the evening before `date`, used to draw sleep windows.
    func hoursAfterEvening(_ time: Date, calendar: Calendar = .current) -> Double {
        let evening = calendar.date(byAdding: .hour, value: -6, to: date) ?? date
        return time.timeIntervalSince(evening) / 3600
    }
}

struct SourcedSegment {
    let source: String
    let segment: SleepSegment
}

struct SleepStageBucket: Identifiable {
    let id = UUID()
    let date: Date
    let stage: SleepStage
    let hours: Double
}

enum SleepAnalyzer {
    /// Groups raw sleep samples into nights. Samples that start between 6 PM and 6 PM the
    /// next day belong to that next day. When more than one app or device recorded the
    /// same night, only the one with the most detail is used, so nothing is counted twice.
    static func nights(from items: [SourcedSegment], in interval: DateInterval, calendar: Calendar = .current) -> [SleepNight] {
        let grouped = Dictionary(grouping: items) { item in
            calendar.startOfDay(for: item.segment.start.addingTimeInterval(6 * 3600))
        }
        var result: [SleepNight] = []
        for (night, nightItems) in grouped {
            guard night >= interval.start, night < interval.end else { continue }
            let bySource = Dictionary(grouping: nightItems) { $0.source }
            guard let best = bySource.values.max(by: { score($0) < score($1) }) else { continue }
            let segments = best.map(\.segment).sorted { $0.start < $1.start }
            let n = SleepNight(date: night, segments: segments)
            if n.asleep > 0 { result.append(n) }
        }
        return result.sorted { $0.date < $1.date }
    }

    private static func score(_ items: [SourcedSegment]) -> Double {
        let asleep = items.filter { $0.segment.stage.isAsleep }.reduce(0) { $0 + $1.segment.duration }
        let staged = items.contains { [SleepStage.rem, .core, .deep].contains($0.segment.stage) }
        return asleep + (staged ? 1_000_000 : 0)
    }

    /// Average hours per stage for each bar of the chart.
    static func stageBuckets(_ nights: [SleepNight], range: TimeRange, calendar: Calendar = .current) -> [SleepStageBucket] {
        let groups: [Date: [SleepNight]]
        if range.showsDailyAverage {
            groups = Dictionary(grouping: nights) { calendar.dateInterval(of: range.unit, for: $0.date)?.start ?? $0.date }
        } else {
            groups = Dictionary(grouping: nights) { $0.date }
        }
        var out: [SleepStageBucket] = []
        for (date, group) in groups {
            for stage in SleepStage.stackOrder {
                let hours = group.reduce(0) { $0 + $1.duration(stage) } / Double(group.count) / 3600
                if hours > 0 { out.append(SleepStageBucket(date: date, stage: stage, hours: hours)) }
            }
        }
        return out.sorted { $0.date < $1.date }
    }
}
