import SwiftUI
import Charts

struct SleepView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        DashboardPage(title: "Sleep", tint: Theme.sleep) {
            let s = store.snapshot(store.range)
            let nights = s.sleep

            if nights.isEmpty {
                Card(title: "No sleep data", systemImage: "bed.double.fill", tint: Theme.sleep) {
                    EmptyState(text: "Wear your Apple Watch to bed with Sleep Focus or a sleep schedule turned on, and your nights show up here.",
                               systemImage: "moon.zzz.fill")
                }
            } else {
                TileGrid {
                    StatTile(title: "Time asleep", value: Fmt.duration(average(nights.map(\.asleep))),
                             systemImage: "bed.double.fill", tint: Theme.sleep,
                             footnote: nights.count == 1 ? "Last night" : "Average of \(nights.count) nights")
                    StatTile(title: "Deep + REM", value: "\(Int((restorativeShare(nights) * 100).rounded()))%",
                             systemImage: "sparkles", tint: SleepStage.deep.color, footnote: "Share of sleep")
                    StatTile(title: "Bedtime", value: averageClock(nights) { $0.bedtime },
                             systemImage: "moon.fill", tint: SleepStage.rem.color, footnote: "Average")
                    StatTile(title: "Wake up", value: averageClock(nights) { $0.wakeTime },
                             systemImage: "sunrise.fill", tint: Theme.steps, footnote: "Average")
                }

                if s.range != .day {
                    Card(title: "Sleep stages", subtitle: s.range.title, systemImage: "chart.bar.fill", tint: Theme.sleep) {
                        SleepStagesChart(nights: nights, range: s.range, interval: s.interval)
                    }
                    Card(title: "Sleep schedule", subtitle: "Bedtime to wake", systemImage: "clock.fill", tint: Theme.sleep) {
                        SleepWindowChart(nights: nights, range: s.range, interval: s.interval)
                    }
                }

                if let last = nights.last {
                    Card(title: s.range == .day ? "Last night" : "Most recent night",
                         subtitle: last.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                         systemImage: "moon.stars.fill", tint: Theme.sleep) {
                        Hypnogram(night: last)
                        StageBreakdown(night: last)
                    }
                }
            }
        }
    }

    private func average(_ values: [Double]) -> Double {
        Summaries.average(values) ?? 0
    }

    private func restorativeShare(_ nights: [SleepNight]) -> Double {
        let asleep = nights.reduce(0) { $0 + $1.asleep }
        guard asleep > 0 else { return 0 }
        let good = nights.reduce(0) { $0 + $1.duration(.deep) + $1.duration(.rem) }
        return good / asleep
    }

    /// Averages clock times around midnight correctly, using hours after 6 PM.
    private func averageClock(_ nights: [SleepNight], _ time: (SleepNight) -> Date) -> String {
        let hours = nights.map { $0.hoursAfterEvening(time($0)) }
        guard let avg = Summaries.average(hours), let last = nights.last else { return "–" }
        let evening = Calendar.current.date(byAdding: .hour, value: -6, to: last.date) ?? last.date
        return Fmt.clock(evening.addingTimeInterval(avg * 3600))
    }
}

struct SleepStagesChart: View {
    let nights: [SleepNight]
    let range: TimeRange
    let interval: DateInterval

    var body: some View {
        let buckets = SleepAnalyzer.stageBuckets(nights, range: range)
        Chart(buckets) { b in
            BarMark(x: .value("Night", b.date, unit: range.unit),
                    y: .value("Hours", b.hours))
                .foregroundStyle(by: .value("Stage", b.stage.label))
        }
        .chartForegroundStyleScale(domain: SleepStage.stackOrder.map(\.label),
                                   range: SleepStage.stackOrder.map(\.color))
        .chartXScale(domain: interval.start...interval.end)
        .chartXAxis {
            AxisMarks(values: .stride(by: range.axisStride.component, count: range.axisStride.count)) { _ in
                AxisGridLine()
                AxisValueLabel(format: range.axisFormat)
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let h = value.as(Double.self) { Text("\(Int(h))h") }
                }
            }
        }
        .chartLegend(position: .bottom, spacing: 12)
        .frame(height: 210)
        if range.showsDailyAverage {
            Text("Each bar is the nightly average for that \(range == .year ? "month" : "week").")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

/// Floating bars from bedtime to wake time. Higher on the chart means earlier in the evening.
struct SleepWindowChart: View {
    let nights: [SleepNight]
    let range: TimeRange
    let interval: DateInterval

    private var yDomain: ClosedRange<Double> {
        let starts = nights.map { -$0.hoursAfterEvening($0.bedtime) }
        let ends = nights.map { -$0.hoursAfterEvening($0.wakeTime) }
        let top = (starts.max() ?? -4) + 1
        let bottom = (ends.min() ?? -14) - 1
        return bottom.rounded(.down)...top.rounded(.up)
    }

    var body: some View {
        Chart(nights) { n in
            BarMark(x: .value("Night", n.date, unit: .day),
                    yStart: .value("Bedtime", -n.hoursAfterEvening(n.bedtime)),
                    yEnd: .value("Wake", -n.hoursAfterEvening(n.wakeTime)),
                    width: .ratio(range == .week ? 0.4 : 0.7))
                .foregroundStyle(LinearGradient(colors: [SleepStage.rem.color, Theme.sleep],
                                                startPoint: .top, endPoint: .bottom))
                .cornerRadius(range == .week ? 6 : 2)
        }
        .chartXScale(domain: interval.start...interval.end)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: range.axisStride.component, count: range.axisStride.count)) { _ in
                AxisGridLine()
                AxisValueLabel(format: range.axisFormat)
            }
        }
        .chartYAxis {
            AxisMarks(values: .stride(by: 2)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(Self.clockLabel(hoursAfterSix: -v)) }
                }
            }
        }
        .frame(height: 210)
    }

    static func clockLabel(hoursAfterSix: Double) -> String {
        let base = Calendar.current.startOfDay(for: .now).addingTimeInterval(18 * 3600)
        return base.addingTimeInterval(hoursAfterSix * 3600).formatted(.dateTime.hour())
    }
}

/// Timeline of one night's stages.
struct Hypnogram: View {
    let night: SleepNight

    var body: some View {
        Chart(night.segments) { seg in
            RectangleMark(xStart: .value("Start", seg.start),
                          xEnd: .value("End", seg.end),
                          y: .value("Stage", seg.stage.label),
                          height: .ratio(0.75))
                .foregroundStyle(seg.stage.color.gradient)
                .cornerRadius(3)
        }
        .chartYScale(domain: night.hasStages ? SleepStage.hypnogramOrder.map(\.label) : [SleepStage.awake.label, SleepStage.unspecified.label])
        .chartXScale(domain: night.bedtime...night.wakeTime)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
        .frame(height: 170)
    }
}

struct StageBreakdown: View {
    let night: SleepNight

    var body: some View {
        let stages: [SleepStage] = night.hasStages ? [.awake, .rem, .core, .deep] : [.awake, .unspecified]
        let total = Swift.max(1, stages.reduce(0) { $0 + night.duration($1) })
        VStack(spacing: 10) {
            ForEach(stages) { stage in
                let value = night.duration(stage)
                HStack(spacing: 10) {
                    Circle().fill(stage.color).frame(width: 10, height: 10)
                    Text(stage.label)
                        .font(.subheadline.weight(.medium))
                        .frame(width: 64, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(stage.color.opacity(0.15))
                            Capsule()
                                .fill(stage.color.gradient)
                                .frame(width: Swift.max(4, geo.size.width * value / total))
                        }
                    }
                    .frame(height: 10)
                    Text(Fmt.duration(value))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .frame(width: 56, alignment: .trailing)
                }
            }
        }
        .padding(.top, 4)
    }
}
