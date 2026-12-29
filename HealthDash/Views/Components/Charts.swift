import SwiftUI
import Charts

struct SelectionBubble: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        )
    }
}

private func dateAxis(_ range: TimeRange) -> some AxisContent {
    AxisMarks(values: .stride(by: range.axisStride.component, count: range.axisStride.count)) { _ in
        AxisGridLine()
        AxisValueLabel(format: range.axisFormat)
    }
}

/// Bars per hour/day/week/month, with an average line and tap-and-hold to inspect a bar.
struct MetricBarChart: View {
    let points: [ChartPoint]
    let range: TimeRange
    let interval: DateInterval
    let tint: Color
    let unit: String
    var digits: Int = 0
    var showAverage = true
    var height: CGFloat = 200

    @State private var selectedDate: Date?

    private var selected: ChartPoint? {
        guard let selectedDate else { return nil }
        return points.first { Calendar.current.isDate($0.date, equalTo: selectedDate, toGranularity: range.unit) }
    }

    private var average: Double {
        let values = points.map(\.value).filter { $0 > 0 }
        return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    var body: some View {
        if points.allSatisfy({ $0.value == 0 }) {
            EmptyState(text: "No data for this period.", height: height)
        } else {
            Chart {
                ForEach(points) { p in
                    BarMark(x: .value("Date", p.date, unit: range.unit),
                            y: .value(unit, p.value))
                        .foregroundStyle(tint.gradient)
                        .cornerRadius(4)
                        .opacity(selected == nil || selected?.id == p.id ? 1 : 0.35)
                }
                if showAverage, average > 0, selected == nil {
                    RuleMark(y: .value("Average", average))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text("avg \(Fmt.number(average, digits: digits))")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.date, unit: range.unit))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                        .annotation(position: .top, spacing: 4,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            SelectionBubble(
                                title: range.selectionPrefix + selected.date.formatted(range.selectionFormat),
                                value: "\(Fmt.number(selected.value, digits: digits)) \(unit)",
                                tint: tint)
                        }
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartXScale(domain: interval.start...interval.end)
            .chartXAxis { dateAxis(range) }
            .frame(height: height)
        }
    }
}

/// Smooth line with a soft fill, good for heart rate, HRV and VO2 max trends.
struct MetricLineChart: View {
    let points: [ChartPoint]
    let range: TimeRange
    var interval: DateInterval? = nil
    let tint: Color
    let unit: String
    var digits: Int = 0
    var showPoints = false
    var height: CGFloat = 180

    @State private var selectedDate: Date?

    private var selected: ChartPoint? {
        guard let selectedDate, !points.isEmpty else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = Swift.max((high - low) * 0.25, 1)
        return (low - pad)...(high + pad)
    }

    private var axisValues: AxisMarkValues {
        if interval != nil {
            return .stride(by: range.axisStride.component, count: range.axisStride.count)
        }
        return .automatic(desiredCount: 4)
    }

    private var labelFormat: Date.FormatStyle {
        interval == nil ? Date.FormatStyle.dateTime.month(.abbreviated) : range.axisFormat
    }

    private var xDomain: ClosedRange<Date> {
        if let interval { return interval.start...interval.end }
        let first = points.first?.date ?? .now
        let last = points.last?.date ?? .now
        return first...Swift.max(last, first.addingTimeInterval(3600))
    }

    var body: some View {
        if points.isEmpty {
            EmptyState(text: "No data for this period.", height: height)
        } else {
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("Date", p.date),
                             yStart: .value("Base", yDomain.lowerBound),
                             yEnd: .value(unit, p.value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                }
                ForEach(points) { p in
                    LineMark(x: .value("Date", p.date), y: .value(unit, p.value))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .foregroundStyle(tint)
                }
                if showPoints || points.count < 3 {
                    ForEach(points) { p in
                        PointMark(x: .value("Date", p.date), y: .value(unit, p.value))
                            .symbolSize(28)
                            .foregroundStyle(tint)
                    }
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.date))
                        .foregroundStyle(Color.secondary.opacity(0.3))
                        .annotation(position: .top, spacing: 4,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            SelectionBubble(
                                title: selected.date.formatted(.dateTime.day().month(.abbreviated).hour()),
                                value: "\(Fmt.number(selected.value, digits: digits)) \(unit)",
                                tint: tint)
                        }
                    PointMark(x: .value("Date", selected.date), y: .value(unit, selected.value))
                        .symbolSize(80)
                        .foregroundStyle(tint)
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartXScale(domain: xDomain)
            .chartYScale(domain: yDomain)
            .chartXAxis {
                AxisMarks(values: axisValues) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: labelFormat)
                }
            }
            .frame(height: height)
        }
    }
}

/// Floating bars from lowest to highest heart rate in each bucket.
struct HeartRangeChart: View {
    let points: [RangePoint]
    let range: TimeRange
    let interval: DateInterval
    var height: CGFloat = 200

    @State private var selectedDate: Date?

    private var selected: RangePoint? {
        guard let selectedDate else { return nil }
        return points.first { Calendar.current.isDate($0.date, equalTo: selectedDate, toGranularity: range.unit) }
    }

    var body: some View {
        if points.isEmpty {
            EmptyState(text: "No heart rate readings for this period.", systemImage: "heart", height: height)
        } else {
            Chart {
                ForEach(points) { p in
                    BarMark(x: .value("Date", p.date, unit: range.unit),
                            yStart: .value("Min", p.min),
                            yEnd: .value("Max", p.max),
                            width: .ratio(0.45))
                        .foregroundStyle(LinearGradient(colors: [Theme.heart, Theme.heart.opacity(0.55)],
                                                        startPoint: .top, endPoint: .bottom))
                        .cornerRadius(6)
                        .opacity(selected == nil || selected?.id == p.id ? 1 : 0.35)
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.date, unit: range.unit))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                        .annotation(position: .top, spacing: 4,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            SelectionBubble(
                                title: range.selectionPrefix + selected.date.formatted(range.selectionFormat),
                                value: "\(Fmt.number(selected.min))–\(Fmt.number(selected.max)) bpm",
                                tint: Theme.heart)
                        }
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartXScale(domain: interval.start...interval.end)
            .chartXAxis { dateAxis(range) }
            .frame(height: height)
        }
    }
}

/// Tiny bar chart used inside tiles.
struct Sparkline: View {
    let points: [ChartPoint]
    let tint: Color

    var body: some View {
        Chart(points) { p in
            BarMark(x: .value("Date", p.date, unit: .day), y: .value("Value", p.value))
                .foregroundStyle(tint.gradient)
                .cornerRadius(2)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}
