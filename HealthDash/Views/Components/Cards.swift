import SwiftUI
import Charts

struct Card<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    let tint: Color
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
                Spacer(minLength: 8)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)

            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.10), .clear], startPoint: .top, endPoint: .center))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(tint.opacity(0.14), lineWidth: 1)
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    let systemImage: String
    let tint: Color
    var footnote: String? = nil
    var spark: [ChartPoint] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            if !spark.isEmpty {
                Sparkline(points: spark, tint: tint)
                    .frame(height: 26)
            }
            if let footnote {
                Text(footnote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}

struct TileGrid<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            content
        }
    }
}

/// Big number above a chart, e.g. "8,240 steps · Daily average".
struct ChartHeader: View {
    let summary: MetricSummary
    let unit: String
    var digits: Int = 0

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.primaryLabel.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.number(summary.primary, digits: digits))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .contentTransition(.numericText())
                    Text(unit)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let secondary = summary.secondary, let label = summary.secondaryLabel {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(Fmt.number(secondary, digits: digits)) \(unit)")
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
    }
}

struct EmptyState: View {
    let text: String
    var systemImage: String = "chart.bar.xaxis"
    var height: CGFloat = 120

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: height)
    }
}

struct DemoBanner: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(.yellow)
            Text("You're looking at demo data.")
                .font(.footnote.weight(.medium))
            Spacer()
            if HealthKitService.isAvailable {
                Button("Use my data") {
                    Task {
                        if store.hasConnected {
                            store.useDemoData = false
                        } else {
                            await store.connect()
                        }
                    }
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Capsule().fill(.thinMaterial))
    }
}

struct RangePicker: View {
    @Binding var range: TimeRange

    var body: some View {
        Picker("Range", selection: $range) {
            ForEach(TimeRange.allCases) { r in
                Text(r.label).tag(r)
            }
        }
        .pickerStyle(.segmented)
    }
}
