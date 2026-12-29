import SwiftUI

struct WelcomeView: View {
    @Environment(DashboardStore.self) private var store
    @State private var isConnecting = false

    var body: some View {
        ZStack {
            PageBackground(tint: Theme.move)
            ScrollView {
                VStack(spacing: 28) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [Theme.move, Theme.steps], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 112, height: 112)
                            .shadow(color: Theme.move.opacity(0.4), radius: 20, y: 8)
                        Image(systemName: "waveform.path.ecg.rectangle.fill")
                            .font(.system(size: 50, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.top, 48)

                    VStack(spacing: 8) {
                        Text("Health Dash")
                            .font(.largeTitle.bold())
                        Text("Clear, beautiful dashboards for your Apple Health and Apple Watch data.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        FeatureRow(systemImage: "flame.fill", tint: Theme.move, title: "Activity",
                                   text: "Rings, steps, energy, exercise and distance by day, week, month or year.")
                        FeatureRow(systemImage: "heart.fill", tint: Theme.heart, title: "Heart",
                                   text: "Heart rate range, resting heart rate, HRV and cardio fitness trends.")
                        FeatureRow(systemImage: "figure.cricket", tint: Theme.workouts, title: "Workouts",
                                   text: "Every session, including cricket and cycling, with time in each heart rate zone.")
                        FeatureRow(systemImage: "bed.double.fill", tint: Theme.sleep, title: "Sleep",
                                   text: "Stages, schedule and a timeline of each night.")
                    }
                    .padding(20)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))

                    VStack(spacing: 12) {
                        Button {
                            Task {
                                isConnecting = true
                                await store.connect()
                                isConnecting = false
                            }
                        } label: {
                            HStack {
                                if isConnecting { ProgressView().tint(.white) }
                                Text("Connect Apple Health")
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.move)
                        .controlSize(.large)
                        .disabled(!HealthKitService.isAvailable || isConnecting)

                        Button("Explore with demo data") {
                            store.useDemoData = true
                        }
                        .font(.subheadline.weight(.semibold))

                        Text("Read-only. Your data stays on this iPhone.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        if let message = store.errorMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
    }
}

private struct FeatureRow: View {
    let systemImage: String
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
