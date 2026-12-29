import SwiftUI

private struct LoadKey: Hashable {
    let ranges: [TimeRange]
    let token: Int
}

/// Shared page shell: title, range picker, settings button, pull to refresh and loading.
struct DashboardPage<Content: View>: View {
    let title: String
    let tint: Color
    var showsRangePicker = true
    var fixedRanges: [TimeRange]? = nil
    @ViewBuilder var content: Content

    @Environment(DashboardStore.self) private var store
    @State private var showSettings = false

    private var ranges: [TimeRange] { fixedRanges ?? [store.range] }

    var body: some View {
        @Bindable var bindable = store
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if store.useDemoData { DemoBanner() }
                    if showsRangePicker { RangePicker(range: $bindable.range) }
                    content
                }
                .padding(.horizontal)
                .padding(.bottom, 28)
                .animation(.snappy, value: store.range)
            }
            .background(PageBackground(tint: tint))
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if ranges.contains(where: { store.isLoading($0) }) {
                        ProgressView()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .navigationDestination(for: WorkoutSummary.self) { WorkoutDetailView(workout: $0) }
            .navigationDestination(for: JournalRoute.self) { route in
                switch route {
                case .strength: StrengthView()
                case .food: FoodView()
                case .insights: InsightsView()
                case .records: RecordsView()
                }
            }
            .refreshable { await store.refresh(ranges) }
            .task(id: LoadKey(ranges: ranges, token: store.refreshToken)) {
                for r in ranges { await store.load(r) }
            }
        }
    }
}
