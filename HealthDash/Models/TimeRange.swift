import Foundation

/// The period a dashboard covers, and how its data is bucketed.
enum TimeRange: String, CaseIterable, Identifiable, Hashable {
    case day = "D"
    case week = "W"
    case month = "M"
    case sixMonths = "6M"
    case year = "Y"

    var id: String { rawValue }
    var label: String { rawValue }

    var title: String {
        switch self {
        case .day: return "Today"
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        case .sixMonths: return "Last 6 months"
        case .year: return "Last 12 months"
        }
    }

    /// Calendar unit of one bar / bucket.
    var unit: Calendar.Component {
        switch self {
        case .day: return .hour
        case .week, .month: return .day
        case .sixMonths: return .weekOfYear
        case .year: return .month
        }
    }

    /// Size of one bucket for HealthKit statistics queries.
    var bucket: DateComponents {
        switch self {
        case .day: return DateComponents(hour: 1)
        case .week, .month: return DateComponents(day: 1)
        case .sixMonths: return DateComponents(day: 7)
        case .year: return DateComponents(month: 1)
        }
    }

    /// For long ranges, totals such as steps are shown as a daily average per bucket.
    var showsDailyAverage: Bool { self == .sixMonths || self == .year }

    func interval(now: Date = .now, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        switch self {
        case .day:
            return DateInterval(start: today, end: tomorrow)
        case .week:
            return DateInterval(start: calendar.date(byAdding: .day, value: -6, to: today) ?? today, end: tomorrow)
        case .month:
            return DateInterval(start: calendar.date(byAdding: .day, value: -29, to: today) ?? today, end: tomorrow)
        case .sixMonths:
            let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now) ?? DateInterval(start: today, end: tomorrow)
            let start = calendar.date(byAdding: .weekOfYear, value: -25, to: thisWeek.start) ?? thisWeek.start
            return DateInterval(start: start, end: thisWeek.end)
        case .year:
            let thisMonth = calendar.dateInterval(of: .month, for: now) ?? DateInterval(start: today, end: tomorrow)
            let start = calendar.date(byAdding: .month, value: -11, to: thisMonth.start) ?? thisMonth.start
            return DateInterval(start: start, end: thisMonth.end)
        }
    }

    var axisStride: (component: Calendar.Component, count: Int) {
        switch self {
        case .day: return (.hour, 6)
        case .week: return (.day, 1)
        case .month: return (.day, 7)
        case .sixMonths: return (.month, 1)
        case .year: return (.month, 1)
        }
    }

    var axisFormat: Date.FormatStyle {
        switch self {
        case .day: return .dateTime.hour()
        case .week: return .dateTime.weekday(.abbreviated)
        case .month: return .dateTime.day().month(.abbreviated)
        case .sixMonths: return .dateTime.month(.abbreviated)
        case .year: return .dateTime.month(.narrow)
        }
    }

    var selectionFormat: Date.FormatStyle {
        switch self {
        case .day: return .dateTime.hour()
        case .week, .month: return .dateTime.weekday(.abbreviated).day().month(.abbreviated)
        case .sixMonths: return .dateTime.day().month(.abbreviated)
        case .year: return .dateTime.month(.wide).year()
        }
    }

    /// Prefix shown on a selected bar, e.g. "Week of 3 Mar".
    var selectionPrefix: String {
        self == .sixMonths ? "Week of " : ""
    }
}
