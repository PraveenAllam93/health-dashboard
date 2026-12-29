import SwiftUI

struct AISettingsView: View {
    @State private var key = ""
    @State private var hasKey = OpenRouter.hasKey
    @State private var model = OpenRouter.model
    @State private var error: String?

    var body: some View {
        LookForm {
            Section {
                if hasKey {
                    LabeledContent("OpenRouter key", value: "Saved")
                    Button("Remove key", role: .destructive) { OpenRouter.keychain.delete(); hasKey = false }
                } else {
                    SecureField("OpenRouter key", text: $key)
                    Button("Save key", action: save).disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Link("Get a key at openrouter.ai", destination: URL(string: "https://openrouter.ai/settings/keys")!)
                }
                if let error { Text(error).foregroundStyle(.orange) }
            } footer: {
                Text("AI is off until you add a key. It's kept in this iPhone's Keychain and never backed up. OpenRouter charges your account for each estimate. To use your own OpenAI key, add it in OpenRouter's settings.")
            }
            Section {
                Picker("Model", selection: $model) {
                    ForEach(OpenRouter.models, id: \.id) { Text($0.name).tag($0.id) }
                }
                .onChange(of: model) { OpenRouter.model = model }
            }
            Section("What gets sent") {
                Label("Only a photo you approve, and the description you type with it", systemImage: "photo")
                Label("Faces are covered and location is removed on this iPhone first", systemImage: "face.dashed")
                Label("Never your name, Apple Health data or other logs", systemImage: "hand.raised.fill")
                Label("Only to providers whose policy is to keep nothing and not train on it", systemImage: "lock.fill")
                Text("That last part is the provider's promise, not something the app can check. Requests are also tied to your OpenRouter account.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("AI")
    }

    private func save() {
        do {
            try OpenRouter.keychain.save(Data(key.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
            key = ""
            hasKey = true
            error = nil
        } catch { self.error = "The key couldn't be saved. Try again." }
    }
}
