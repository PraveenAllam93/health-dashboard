import LocalAuthentication
import Observation
import SwiftUI
import UIKit

/// Optional Face ID lock. Uses its own window so it also covers open sheets.
@Observable
@MainActor
final class AppLock {
    private(set) var isEnabled = UserDefaults.standard.bool(forKey: "appLockEnabled")
    private(set) var isLocked = UserDefaults.standard.bool(forKey: "appLockEnabled")
    private(set) var message: String?

    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var isAsking = false

    /// Face ID, with the iPhone passcode as fallback. Turning the lock on or off needs it too.
    func setEnabled(_ on: Bool) async {
        guard on != isEnabled, await authenticate(on ? "Turn on the app lock" : "Turn off the app lock") else { return }
        isEnabled = on
        isLocked = false
        UserDefaults.standard.set(on, forKey: "appLockEnabled")
    }

    func unlock() async {
        guard isLocked, await authenticate("Open your health data") else { return }
        isLocked = false
        hideCover()
    }

    func phaseChanged(_ phase: ScenePhase) {
        guard isEnabled else { return }
        switch phase {
        case .background:
            isLocked = true
            showCover()
        case .inactive:
            showCover()   // hides the app switcher preview
        case .active:
            if isLocked {
                showCover()
                Task { await unlock() }
            } else {
                hideCover()
            }
        @unknown default: break
        }
    }

    private func authenticate(_ reason: String) async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        do {
            let ok = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            message = nil
            return ok
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func showCover() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.rootViewController = UIHostingController(rootView: LockCover(lock: self))
        w.isHidden = false
        window = w
    }

    private func hideCover() {
        window?.isHidden = true
        window = nil
    }
}

private struct LockCover: View {
    let lock: AppLock

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(Theme.move)
                    .accessibilityHidden(true)
                if lock.isLocked {
                    Text("Health Dash is locked").font(.headline)
                    if let message = lock.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Button("Unlock") { Task { await lock.unlock() } }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                }
            }
            .padding(32)
        }
    }
}
