import Foundation
import Observation

/// Holds the loaded data for each time range and the app's few settings.
@Observable
@MainActor
final class DashboardStore {
    var range: TimeRange = .week
    private(set) var snapshots: [TimeRange: HealthSnapshot] = [:]
    private(set) var loading: Set<TimeRange> = []
    private(set) var refreshToken = 0
    private(set) var age: Int?
    var errorMessage: String?

    var useDemoData: Bool {
        didSet {
            UserDefaults.standard.set(useDemoData, forKey: Keys.demo)
            invalidate()
        }
    }

    var hasConnected: Bool {
        didSet { UserDefaults.standard.set(hasConnected, forKey: Keys.connected) }
    }

    /// 0 means "work it out from your age".
    var maxHeartRateOverride: Int {
        didSet { UserDefaults.standard.set(maxHeartRateOverride, forKey: Keys.maxHR) }
    }

    @ObservationIgnored private let service = HealthKitService()

    private enum Keys {
        static let demo = "useDemoData"
        static let connected = "hasConnectedHealth"
        static let maxHR = "maxHeartRateOverride"
    }

    init() {
        let defaults = UserDefaults.standard
        useDemoData = defaults.bool(forKey: Keys.demo) || !HealthKitService.isAvailable
        hasConnected = defaults.bool(forKey: Keys.connected)
        maxHeartRateOverride = defaults.integer(forKey: Keys.maxHR)
    }

    // MARK: Heart rate zones

    var maxHeartRate: Int {
        if maxHeartRateOverride > 0 { return maxHeartRateOverride }
        if let age { return max(120, 220 - age) }
        return 190
    }

    var maxHeartRateSource: String {
        if maxHeartRateOverride > 0 { return "You set this in Settings." }
        if let age { return "Estimated as 220 minus your age (\(age))." }
        return "A default of 190 bpm. Add your birthday in the Health app, or set your own in Settings."
    }

    // MARK: Data

    func snapshot(_ range: TimeRange) -> HealthSnapshot {
        snapshots[range] ?? .empty(range)
    }

    func isLoading(_ range: TimeRange) -> Bool { loading.contains(range) }
    var isLoadingAnything: Bool { !loading.isEmpty }

    func connect() async {
        guard HealthKitService.isAvailable else {
            errorMessage = "Apple Health isn't available on this device."
            return
        }
        do {
            try await service.requestAuthorization()
            errorMessage = nil
            hasConnected = true
            useDemoData = false
            invalidate()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Drops cached data so every visible dashboard reloads.
    func invalidate() {
        snapshots.removeAll()
        refreshToken &+= 1
    }

    func load(_ range: TimeRange, force: Bool = false) async {
        if !force, snapshots[range] != nil { return }
        guard !loading.contains(range) else { return }
        loading.insert(range)
        defer { loading.remove(range) }

        if useDemoData {
            snapshots[range] = DemoData.snapshot(for: range)
            return
        }
        if age == nil { age = service.age() }
        snapshots[range] = await service.snapshot(for: range)
    }

    // MARK: Body

    private(set) var healthBody: [BodyKind: [ChartPoint]] = [:]
    /// Apple Health can share weight, body fat and waist, but hasn't been asked yet.
    private(set) var canAskForBody = false

    var documentFiles: PhotoStore { useDemoData ? .demoDocuments : .documents }

    func loadBody() async {
        guard !useDemoData, hasConnected else { healthBody = [:]; canAskForBody = false; return }
        let body = await service.body(), ask = await service.hasNewPermissions()
        guard !Task.isCancelled, !useDemoData else { return }
        healthBody = body
        canAskForBody = ask
    }

    func askForBody() async {
        do { try await service.requestAuthorization() } catch { errorMessage = error.localizedDescription }
        await loadBody()
    }

    func bodyPoints(_ kind: BodyKind, own: [BodyEntry]) -> [BodyPoint] {
        BodyMath.merge(health: useDemoData ? [] : healthBody[kind] ?? [],
                       own: own.filter { $0.kind == kind }.map { BodyPoint(date: $0.date, value: $0.value, isOwn: true) })
    }

    // MARK: Insights

    private(set) var analysis: Analysis?
    @ObservationIgnored private var history: (days: [DayRecord], loaded: Date, maxHR: Int, demo: Bool)?

    /// Reading a year is slow, so it's reused for 15 minutes.
    func loadAnalysis(lastMeals: [Date: Double]) async {
        let demo = useDemoData
        if !demo, age == nil { age = service.age() }
        let maxHR = maxHeartRate
        if history == nil || history?.demo != demo || history?.maxHR != maxHR || Date.now.timeIntervalSince(history?.loaded ?? .distantPast) > 900 {
            if history?.demo != demo { analysis = nil }
            let days = demo ? await Task.detached { DemoData.history(maxHR: maxHR) }.value : await service.history(maxHR: maxHR)
            guard !Task.isCancelled, demo == useDemoData else { return }
            history = (days, .now, maxHR, demo)
        }
        guard let days = history?.days else { return }
        let result = await Task.detached {
            InsightEngine.analyze(days.map { d in
                var d = d
                d.lastMeal = lastMeals[d.date]
                return d
            })
        }.value
        guard !Task.isCancelled, demo == useDemoData else { return }
        analysis = result
    }

    func refresh(_ ranges: [TimeRange]) async {
        for r in ranges { await load(r, force: true) }
        history = nil
        refreshToken &+= 1
    }

    func heartRate(for workout: WorkoutSummary) async -> [HeartRateSample] {
        if useDemoData || workout.isDemo {
            return DemoData.heartRate(for: workout, maxHR: maxHeartRate)
        }
        return (try? await service.heartRate(from: workout.start, to: workout.end)) ?? []
    }
}
