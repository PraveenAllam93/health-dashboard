import SwiftUI

struct HeartView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        DashboardPage(title: "Heart", tint: Theme.heart) {
            let s = store.snapshot(store.range)
            let r = store.range

            TileGrid {
                StatTile(title: "Resting HR", value: average(s.restingHeartRate), unit: "bpm",
                         systemImage: "heart.fill", tint: Theme.heart, footnote: "Average")
                StatTile(title: "HRV", value: average(s.hrv), unit: "ms",
                         systemImage: "waveform.path.ecg", tint: Theme.hrv, footnote: "Average")
                StatTile(title: "Walking HR", value: average(s.walkingHeartRate), unit: "bpm",
                         systemImage: "figure.walk", tint: Theme.walkingHeart, footnote: "Average")
                StatTile(title: "Cardio fitness", value: s.vo2Max.last.map { Fmt.number($0.value, digits: 1) } ?? "–",
                         unit: "VO₂ max", systemImage: "lungs.fill", tint: Theme.vo2, footnote: "Latest")
            }

            Card(title: "Heart rate", subtitle: r.title, systemImage: "heart.fill", tint: Theme.heart) {
                if let low = s.heartRate.map(\.min).min(), let high = s.heartRate.map(\.max).max() {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Fmt.number(low))–\(Fmt.number(high))")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        Text("bpm")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                HeartRangeChart(points: s.heartRate, range: r, interval: s.interval)
            }

            Card(title: "Resting heart rate", subtitle: r.title, systemImage: "bed.double.fill", tint: Theme.heart) {
                ChartHeader(summary: Summaries.discrete(s.restingHeartRate), unit: "bpm")
                MetricLineChart(points: s.restingHeartRate, range: r, interval: s.interval, tint: Theme.heart, unit: "bpm")
                Text("A lower resting heart rate usually goes with better cardio fitness.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Card(title: "Heart rate variability", subtitle: r.title, systemImage: "waveform.path.ecg", tint: Theme.hrv) {
                ChartHeader(summary: Summaries.discrete(s.hrv), unit: "ms")
                MetricLineChart(points: s.hrv, range: r, interval: s.interval, tint: Theme.hrv, unit: "ms", showPoints: r == .day)
                Text("HRV (SDNN) moves a lot from day to day. Your own trend matters more than any single number.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Card(title: "Walking heart rate", subtitle: r.title, systemImage: "figure.walk", tint: Theme.walkingHeart) {
                ChartHeader(summary: Summaries.discrete(s.walkingHeartRate), unit: "bpm")
                MetricLineChart(points: s.walkingHeartRate, range: r, interval: s.interval, tint: Theme.walkingHeart, unit: "bpm")
            }

            Card(title: "Cardio fitness (VO₂ max)", subtitle: vo2Subtitle(s), systemImage: "lungs.fill", tint: Theme.vo2) {
                if let first = s.vo2Max.first, let last = s.vo2Max.last {
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("LATEST")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Fmt.number(last.value, digits: 1))
                                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                                Text("mL/kg·min")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        let change = last.value - first.value
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("CHANGE")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Label("\(change >= 0 ? "+" : "")\(Fmt.number(change, digits: 1))",
                                  systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(change >= 0 ? Theme.exercise : Theme.steps)
                        }
                    }
                }
                MetricLineChart(points: s.vo2Max, range: r, tint: Theme.vo2, unit: "VO₂ max", digits: 1, showPoints: true)
                Text("Apple Watch estimates this during outdoor walks, runs and hikes. It shows at least the last 90 days because readings are spread out.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HeartZonesCard(maxHR: store.maxHeartRate, source: store.maxHeartRateSource)
        }
    }

    private func average(_ points: [ChartPoint]) -> String {
        guard let avg = Summaries.average(points.map(\.value)) else { return "–" }
        return Fmt.number(avg)
    }

    private func vo2Subtitle(_ s: HealthSnapshot) -> String {
        "\(s.vo2Max.count) reading\(s.vo2Max.count == 1 ? "" : "s")"
    }
}

struct HeartZonesCard: View {
    let maxHR: Int
    let source: String

    var body: some View {
        Card(title: "Your heart rate zones", subtitle: "Max \(maxHR) bpm", systemImage: "gauge.with.dots.needle.67percent", tint: Theme.steps) {
            VStack(spacing: 8) {
                ForEach(HeartZones.zones(maxHR: maxHR).reversed()) { zone in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(zone.color.gradient)
                            .frame(width: 6, height: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Zone \(zone.number)")
                                .font(.subheadline.weight(.semibold))
                            Text(zone.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(zone.rangeText)
                            .font(.subheadline.monospacedDigit())
                    }
                }
            }
            Text("\(source) Open any workout to see the time you spent in each zone.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
