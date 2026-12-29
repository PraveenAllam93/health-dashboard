import Foundation
import SwiftData

enum BodyKind: String, CaseIterable, Identifiable, Codable {
    case weight, bodyFat, waist, chest, hips, arm, thigh
    var id: String { rawValue }

    var name: String { self == .bodyFat ? "Body fat" : rawValue.capitalized }
    var unit: String {
        switch self {
        case .weight: "kg"
        case .bodyFat: "%"
        default: "cm"
        }
    }

    /// Anything outside is almost certainly a typing slip.
    var allowed: ClosedRange<Double> {
        switch self {
        case .weight: 20...400
        case .bodyFat: 2...75
        default: 10...300
        }
    }

    func text(_ v: Double) -> String { "\(Fmt.number(v, digits: 1)) \(unit)" }
}

/// One measurement you typed in.
@Model
final class BodyEntry {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var date: Date = Date.now
    var kindRaw: String = BodyKind.weight.rawValue
    var value: Double = 0

    init(_ kind: BodyKind, value: Double, date: Date = .now) {
        kindRaw = kind.rawValue
        self.value = value
        self.date = date
    }

    var kind: BodyKind { BodyKind(rawValue: kindRaw) ?? .weight }
}

enum DocumentKind: String, CaseIterable, Identifiable, Codable {
    case bloodTest, checkup, scan, prescription, vaccine, other
    var id: String { rawValue }

    var name: String {
        switch self {
        case .bloodTest: "Blood test"
        case .checkup: "Checkup"
        case .scan: "Scan or X-ray"
        case .prescription: "Prescription"
        case .vaccine: "Vaccine"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .bloodTest: "drop.fill"
        case .checkup: "stethoscope"
        case .scan: "rays"
        case .prescription: "pills.fill"
        case .vaccine: "syringe.fill"
        case .other: "doc.text.fill"
        }
    }
}

/// A health document. The file itself is always a PDF, kept in `PhotoStore.documents`.
@Model
final class HealthDocument {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    /// The date on the document, not the day you added it.
    var date: Date = Date.now
    var title: String = ""
    var kindRaw: String = DocumentKind.other.rawValue
    var notes: String = ""
    var fileID: UUID?

    init(title: String, kind: DocumentKind, date: Date = .now) {
        self.title = title
        kindRaw = kind.rawValue
        self.date = date
    }

    var kind: DocumentKind { DocumentKind(rawValue: kindRaw) ?? .other }
}

struct BodyPoint: Identifiable, Equatable {
    let date: Date
    let value: Double
    let isOwn: Bool
    var id: Date { date }
}

enum BodyMath {
    /// One point per day, oldest first. What you typed wins over Apple Health on the same day.
    static func merge(health: [ChartPoint], own: [BodyPoint], calendar: Calendar = .current) -> [BodyPoint] {
        let all = health.map { BodyPoint(date: $0.date, value: $0.value, isOwn: false) } + own
        return Dictionary(grouping: all) { calendar.startOfDay(for: $0.date) }.values.compactMap { day in
            day.max { ($0.isOwn ? 1 : 0, $0.date) < ($1.isOwn ? 1 : 0, $1.date) }
        }.sorted { $0.date < $1.date }
    }

    /// The newest value against one from about a month earlier.
    static func change(_ points: [BodyPoint]) -> (amount: Double, since: Date)? {
        guard let last = points.last else { return nil }
        let day: TimeInterval = 86_400
        guard let past = points.last(where: { $0.date <= last.date - 28 * day }), past.date >= last.date - 90 * day else { return nil }
        return (last.value - past.value, past.date)
    }

    /// Change per week over the last 8 weeks of readings, from a straight-line fit. Nil when there's too little to tell.
    static func weeklyTrend(_ points: [BodyPoint]) -> Double? {
        guard let last = points.last else { return nil }
        let recent = points.filter { $0.date > last.date - 56 * 86_400 }
        guard recent.count >= 5, let first = recent.first, last.date.timeIntervalSince(first.date) >= 21 * 86_400 else { return nil }
        let x = recent.map { $0.date.timeIntervalSince(first.date) / (7 * 86_400) }, y = recent.map(\.value)
        guard let mx = Stats.mean(x), let my = Stats.mean(y) else { return nil }
        let spread = x.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        return zip(x, y).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / spread
    }

    /// The average of the two weeks up to each point, so one heavy dinner doesn't look like a trend.
    static func smooth(_ points: [BodyPoint]) -> [BodyPoint] {
        points.map { p in
            let near = points.filter { $0.date <= p.date && $0.date > p.date - 14 * 86_400 }.map(\.value)
            return BodyPoint(date: p.date, value: Stats.mean(near) ?? p.value, isOwn: p.isOwn)
        }
    }
}
