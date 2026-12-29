import SwiftData
import SwiftUI

/// Loads the year of history that readiness and insights need.
struct LoadsAnalysis: ViewModifier {
    @Environment(DashboardStore.self) private var store
    @Query private var foods: [FoodEntry]

    func body(content: Content) -> some View {
        content.task(id: "\(store.refreshToken)-\(foods.count)") {
            let calendar = Calendar.current
            var last: [Date: Double] = [:]
            for f in foods {
                let day = calendar.startOfDay(for: f.date)
                last[day] = max(last[day] ?? 0, f.date.timeIntervalSince(day) / 3600)
            }
            await store.loadAnalysis(lastMeals: last)
        }
    }
}

struct ReadinessHeader: View {
    let readiness: Readiness

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            PixelScore(score: readiness.score, color: Self.color(readiness.score))
            VStack(alignment: .leading, spacing: 6) {
                Text(readiness.headline).font(.wide(.title3, .bold)).fixedSize(horizontal: false, vertical: true)
                Text(readiness.advice).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
    }

    static func color(_ score: Int) -> Color { score < 45 ? Theme.amber : score > 55 ? Theme.mint : Theme.blue }
}

/// Top of the Summary tab.
struct ReadinessCard: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        NavigationLink(value: JournalRoute.insights) {
            Card(title: "Today for you", subtitle: "See why", systemImage: "gauge.with.needle", tint: Theme.distance) {
                if let r = store.analysis?.readiness {
                    ReadinessHeader(readiness: r)
                } else if store.analysis == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 90)
                } else {
                    Text("Needs last night's sleep or today's heart data, plus two weeks of history. Tap to see your other insights.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct StoryCard: View {
    let story: WeekStory

    var body: some View {
        Card(title: "Your week", systemImage: "text.book.closed", tint: Theme.hrv) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(story.lines) { line in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: line.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.hrv).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(line.text).font(.subheadline)
                        }
                    }
                }
            }
        }
    }
}

extension Metric {
    var tint: Color {
        switch self {
        case .sleep, .deepRem: Theme.sleep
        case .hrv: Theme.hrv
        case .resting: Theme.heart
        case .effort: Theme.workouts
        case .steps: Theme.steps
        }
    }
}

/// Two groups of your own days on one scale, so you can see how far apart they really are.
struct DiscoveryCard: View {
    let discovery: Discovery

    var body: some View {
        let d = discovery
        let all = d.a.values + d.b.values
        let domain = (all.min() ?? 0)...max(all.max() ?? 1, (all.min() ?? 0) + 0.001)
        VStack(alignment: .leading, spacing: 14) {
            Text(d.title).font(.wide(.headline, .bold)).fixedSize(horizontal: false, vertical: true)
            ForEach([d.a, d.b], id: \.label) { g in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(g.label.trimmingCharacters(in: .whitespaces)).font(.subheadline.weight(.medium))
                        Text("\(g.values.count) days").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(d.metric.text(g.mean)).font(.wide(.subheadline))
                    }
                    PixelSpread(values: g.values, mean: g.mean, domain: domain, color: d.metric.tint.opacity(g == d.a ? 1 : 0.4))
                }
                .accessibilityElement(children: .combine)
            }
            Text(d.suggestion).font(.subheadline)
            Text(d.isStrong ? "Clear pattern" : "Likely pattern, worth watching").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
