import SwiftUI
import Charts

struct Card<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    let tint: Color
    @ViewBuilder var content: Content

    @Environment(\.isTrippy) private var trippy

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if trippy { IconBadge(systemImage: systemImage, tint: tint) }
                Text(title)
                    .font(trippy ? .system(.headline, design: .monospaced).weight(.bold) : .wide(.subheadline))
                Spacer(minLength: 8)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            content
        }
        .padding(.horizontal, trippy ? 16 : 0)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(tint)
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
    @Environment(\.isTrippy) private var trippy

    var body: some View {
        if trippy { tile } else { row }
    }

    /// The minimal themes list numbers like a ledger instead of boxing each one.
    private var row: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
                if let footnote { Text(footnote).font(.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if !spark.isEmpty { PixelColumns(values: spark.map(\.value), tint: tint).frame(width: 74, height: 26) }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.wide(.title3)).foregroundStyle(tint).contentTransition(.numericText())
                if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minWidth: 104, alignment: .trailing)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.14)).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                IconBadge(systemImage: systemImage, tint: tint, size: 24)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.wide(.title, .semibold))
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
                PixelColumns(values: spark.map(\.value), tint: tint)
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
        .surface(tint, radius: 20)
    }
}

struct TileGrid<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.isTrippy) private var trippy

    var body: some View {
        if trippy {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) { content }
        } else {
            VStack(spacing: 0) { content }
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
                        .font(.wide(.largeTitle, .bold))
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
