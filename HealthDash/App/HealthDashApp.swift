import SwiftUI

@main
struct HealthDashApp: App {
    @State private var store = DashboardStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}

/// Shows the welcome screen until Apple Health is connected (or demo data is on).
struct RootView: View {
    @Environment(DashboardStore.self) private var store

    var body: some View {
        Group {
            if store.hasConnected || store.useDemoData {
                MainTabView()
            } else {
                WelcomeView()
            }
        }
        .animation(.default, value: store.hasConnected)
        .animation(.default, value: store.useDemoData)
    }
}

struct MainTabView: View {
    @Environment(DashboardStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            OverviewView()
                .tabItem { Label("Summary", systemImage: "heart.text.square.fill") }
            ActivityView()
                .tabItem { Label("Activity", systemImage: "flame.fill") }
            HeartView()
                .tabItem { Label("Heart", systemImage: "heart.fill") }
            WorkoutsView()
                .tabItem { Label("Workouts", systemImage: "figure.run") }
            SleepView()
                .tabItem { Label("Sleep", systemImage: "bed.double.fill") }
        }
        .onChange(of: scenePhase) { _, phase in
            // Fresh numbers every time you come back to the app.
            if phase == .active { store.invalidate() }
        }
    }
}
