import SwiftData
import SwiftUI

@main
struct HealthDashApp: App {
    @State private var store = DashboardStore()
    @State private var lock = AppLock()
    @State private var backup = BackupManager()
    @State private var rest = RestTimer()
    @State private var looks = LookStore()

    init() {
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFont.systemFont(ofSize: 32, weight: .bold, width: .expanded)]
        bar.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 16, weight: .semibold, width: .expanded)]
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(lock)
                .environment(backup)
                .environment(rest)
                .environment(looks)
                .environment(\.isTrippy, looks.look == .trippy)
                .environment(\.lookAnimates, looks.animates)
                .tint(looks.look == .trippy ? PixelArt.pink : Theme.move)
        }
    }
}

/// Shows the welcome screen until Apple Health is connected (or demo data is on).
struct RootView: View {
    @Environment(DashboardStore.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(BackupManager.self) private var backup
    @Environment(LookStore.self) private var looks
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.hasConnected || store.useDemoData {
                switch store.useDemoData ? JournalDatabase.demo : JournalDatabase.real {
                case .success(let container):
                    MainTabView()
                        .modelContainer(container)
                        .id(store.useDemoData)   // demo and real logs never share a screen
                case .failure(let error):
                    ContentUnavailableView("Your logs couldn't be opened", systemImage: "externaldrive.badge.exclamationmark",
                                           description: Text("Nothing was deleted. Restart the iPhone and try again.\n\n\(error.localizedDescription)"))
                }
            } else {
                WelcomeView()
            }
        }
        .animation(.default, value: store.hasConnected)
        .animation(.default, value: store.useDemoData)
        .onAppear { looks.apply() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { looks.apply() }
            lock.phaseChanged(phase)
            if phase == .background { Task { await backup.backUpIfNeeded() } }
        }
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
