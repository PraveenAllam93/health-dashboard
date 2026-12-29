import SwiftUI
import Charts

struct WorkoutDetailView: View {
    let workout: WorkoutSummary

    @Environment(DashboardStore.self) private var store
    @State private var samples: [HeartRateSample] = []
    @State private var loaded = false

    private var tint: Color { workout.activityType.color }
    private var maxHR: Int { store.maxHeartRate }
    private var zones: [HeartZone] { HeartZones.timeInZones(samples, maxHR: maxHR) }

    private var averageHR: Double? {
        workout.averageHeartRate ?? Summaries.average(samples.map(\.bpm))
    }

    private var peakHR: Double? {
        workout.maxHeartRate ?? samples.map(\.bpm).max()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header

                TileGrid {
                    StatTile(title: "Duration", value: Fmt.duration(workout.duration), systemImage: "timer", tint: tint)
                    StatTile(title: "Active energy", value: workout.energy.map { Fmt.number($0) } ?? "–", unit: "kcal",
                             systemImage: "flame.fill", tint: Theme.energy)
                    StatTile(title: "Avg heart rate", value: averageHR.map { Fmt.number($0) } ?? "–", unit: "bpm",
                             systemImage: "heart.fill", tint: Theme.heart)
                    StatTile(title: "Max heart rate", value: peakHR.map { Fmt.number($0) } ?? "–", unit: "bpm",
                             systemImage: "bolt.heart.fill", tint: Theme.heart)
                    if let km = workout.distance {
                        StatTile(title: "Distance", value: Fmt.number(km, digits: 2), unit: "km",
                                 systemImage: "map.fill", tint: Theme.distance)
                    }
                    if let speed = workout.averageSpeed {
                        StatTile(title: "Avg speed", value: Fmt.number(speed, digits: 1), unit: "km/h",
                                 systemImage: "speedometer", tint: Theme.distance)
                    }
                }

                Card(title: "Heart rate", subtitle: "\(samples.count) readings", systemImage: "heart.fill", tint: Theme.heart) {
                    if samples.count > 1 {
                        WorkoutHeartChart(samples: samples, zones: HeartZones.zones(maxHR: maxHR),
                                          start: workout.start, end: workout.end)
                    } else if loaded {
                        EmptyState(text: "No heart rate readings were saved with this workout.", systemImage: "heart")
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    }
                }

                if samples.count > 1 {
                    Card(title: "Time in heart rate zones", subtitle: "Max \(maxHR) bpm", systemImage: "gauge.with.dots.needle.67percent", tint: Theme.steps) {
                        ZoneBars(zones: zones)
                        Text(store.maxHeartRateSource)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 28)
        }
        .background(PageBackground(tint: tint))
        .navigationTitle(workout.activityType.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: workout.id) {
            samples = await store.heartRate(for: workout)
            loaded = true
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: workout.activityType.symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Circle().fill(tint.gradient))
                .shadow(color: tint.opacity(0.4), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(workout.activityType.name)
                    .font(.title2.weight(.bold))
                Text(workout.start.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(Fmt.clock(workout.start)) – \(Fmt.clock(workout.end))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.top, 8)
    }
}

struct WorkoutHeartChart: View {
    let samples: [HeartRateSample]
    let zones: [HeartZone]
    let start: Date
    let end: Date

    /// Keep the chart fast on long rides: at most about 400 points.
    private var points: [HeartRateSample] {
        let step = Swift.max(1, samples.count / 400)
        return stride(from: 0, to: samples.count, by: step).map { samples[$0] }
    }

    private var yDomain: ClosedRange<Double> {
        let values = samples.map(\.bpm)
        let low = (values.min() ?? 60) - 10
        let high = (values.max() ?? 180) + 10
        return low...Swift.max(high, low + 20)
    }

    private struct Band: Identifiable {
        let id: Int
        let low: Double
        let high: Double
        let color: Color
    }

    private var bands: [Band] {
        zones.compactMap { z in
            let low = Swift.max(Double(z.lower), yDomain.lowerBound)
            let high = Swift.min(Double(z.upper.map { $0 + 1 } ?? 260), yDomain.upperBound)
            guard high > low else { return nil }
            return Band(id: z.number, low: low, high: high, color: z.color)
        }
    }

    var body: some View {
        Chart {
            ForEach(bands) { band in
                RectangleMark(xStart: .value("Start", start), xEnd: .value("End", end),
                              yStart: .value("Low", band.low), yEnd: .value("High", band.high))
                    .foregroundStyle(band.color.opacity(0.12))
            }
            ForEach(points) { s in
                LineMark(x: .value("Time", s.date), y: .value("BPM", s.bpm))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .foregroundStyle(Theme.heart)
            }
        }
        .chartXScale(domain: start...Swift.max(end, start.addingTimeInterval(60)))
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
        .frame(height: 220)
    }
}

struct ZoneBars: View {
    let zones: [HeartZone]

    var body: some View {
        let total = Swift.max(1, zones.reduce(0) { $0 + $1.seconds })
        VStack(spacing: 12) {
            ForEach(zones.reversed()) { zone in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Zone \(zone.number)")
                            .font(.subheadline.weight(.semibold))
                        Text(zone.rangeText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 92, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(zone.color.opacity(0.15))
                            Capsule()
                                .fill(zone.color.gradient)
                                .frame(width: Swift.max(4, geo.size.width * zone.seconds / total))
                        }
                    }
                    .frame(height: 12)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(Fmt.duration(zone.seconds))
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Text("\(Int((zone.seconds / total * 100).rounded()))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 54, alignment: .trailing)
                }
            }
        }
    }
}
