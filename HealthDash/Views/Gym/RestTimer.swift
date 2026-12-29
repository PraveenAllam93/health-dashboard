import Observation
import SwiftUI
import UserNotifications

/// Counts down between sets, and notifies you if the app is in the background.
@Observable
@MainActor
final class RestTimer {
    private(set) var endsAt: Date?
    private(set) var total: TimeInterval = 0
    private(set) var finishedCount = 0
    /// 0 turns the timer off.
    var length: Int = UserDefaults.standard.object(forKey: "restSeconds") as? Int ?? 90 {
        didSet { UserDefaults.standard.set(length, forKey: "restSeconds") }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    private static let noteID = "rest-finished"

    func start() {
        guard length > 0 else { return }
        total = TimeInterval(length)
        run(until: .now.addingTimeInterval(total))
    }

    func add(_ seconds: TimeInterval) {
        guard let endsAt else { return }
        total += seconds
        run(until: endsAt.addingTimeInterval(seconds))
    }

    func stop() {
        task?.cancel()
        endsAt = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.noteID])
    }

    private func run(until end: Date) {
        task?.cancel()
        endsAt = end
        task = Task { [weak self] in
            await Self.schedule(at: end)
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            endsAt = nil
            finishedCount += 1
        }
    }

    private static func schedule(at end: Date) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, !Task.isCancelled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest is over"
        content.body = "Time for your next set."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: noteID, content: content, trigger: trigger))
    }
}

struct RestBar: View {
    @Environment(RestTimer.self) private var rest

    var body: some View {
        if let end = rest.endsAt {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let left = max(0, end.timeIntervalSince(context.date))
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Theme.strength.opacity(0.2), lineWidth: 5)
                        Circle().trim(from: 0, to: rest.total > 0 ? left / rest.total : 0)
                            .stroke(Theme.strength, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Rest").font(.caption).foregroundStyle(.secondary)
                        Text(Duration.seconds(left.rounded(.up)).formatted(.time(pattern: .minuteSecond)))
                            .font(.wide(.title3, .bold).monospacedDigit())
                    }
                    Spacer()
                    Button("+15 s") { rest.add(15) }.buttonStyle(.bordered)
                    Button("Skip") { rest.stop() }.buttonStyle(.borderedProminent)
                }
                .buttonBorderShape(.capsule)
                .tint(Theme.strength)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal)
            .padding(.bottom, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
