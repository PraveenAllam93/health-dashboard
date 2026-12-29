import SwiftUI

struct SettingsView: View {
    @Environment(DashboardStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bindable = store
        NavigationStack {
            Form {
                Section {
                    Toggle("Show demo data", isOn: $bindable.useDemoData)
                    if !store.hasConnected && HealthKitService.isAvailable {
                        Button("Connect Apple Health") {
                            Task { await store.connect() }
                        }
                    }
                    Button("Reload data") { store.invalidate() }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Demo data is made up. It's handy in the Simulator, which has no Health data.")
                }

                Section {
                    Toggle("Set my own max heart rate", isOn: Binding(
                        get: { store.maxHeartRateOverride > 0 },
                        set: { store.maxHeartRateOverride = $0 ? store.maxHeartRate : 0 }
                    ))
                    if store.maxHeartRateOverride > 0 {
                        Stepper("Max: \(store.maxHeartRateOverride) bpm", value: $bindable.maxHeartRateOverride, in: 120...220)
                    }
                    LabeledContent("Zones use", value: "\(store.maxHeartRate) bpm")
                } header: {
                    Text("Heart rate zones")
                } footer: {
                    Text(store.maxHeartRateSource)
                }

                Section("Privacy") {
                    Text("Health Dash only reads your data, on this iPhone. It has no account, no server, no ads and no tracking, and it never writes to Apple Health.")
                    Text("To change what it can read, open the Health app, tap your profile picture, then Apps, then Health Dash.")
                        .foregroundStyle(.secondary)
                    if let url = URL(string: "x-apple-health://") {
                        Link("Open the Health app", destination: url)
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("Built with SwiftUI, HealthKit and Swift Charts. No third-party code.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
