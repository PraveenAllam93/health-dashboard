import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @Environment(BackupManager.self) private var backup
    @State private var picking: Picking?
    @State private var setup: SetupFolder?
    @State private var restoreFile: SetupFolder?
    @State private var confirmOff = false
    @State private var problem: String?

    private enum Picking { case folder, file }
    struct SetupFolder: Identifiable {
        let url: URL
        var existing: BackupHeader?
        var id: URL { url }
    }

    var body: some View {
        LookForm {
            Section {
                if backup.isOn {
                    LabeledContent("Folder", value: backup.folderName ?? "")
                    LabeledContent("Last backup", value: backup.lastBackup?.formatted(.relative(presentation: .named)) ?? "Never")
                    if let error = backup.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Button("Back up now") { Task { await backup.backUpNow() } }
                    Button("Change folder or passphrase") { picking = .folder }
                    Button("Turn off backup", role: .destructive) { confirmOff = true }
                } else {
                    Button("Choose a folder") { picking = .folder }
                }
            } footer: {
                Text("Pick a folder in iCloud Drive to keep a copy if you lose this iPhone. Backups run when you leave the app after a change. They hold only what you log here, encrypted with your passphrase. Apple Health data isn't included.")
            }
            Section {
                Button("Restore from a backup") { picking = .file }
            } footer: {
                Text("Choose the backup folder to bring back photos and documents too. Restoring adds missing logs and replaces older copies. It doesn't delete logs already on this iPhone.")
            }
        }
        .disabled(backup.isWorking)
        .overlay { if backup.isWorking { ProgressView().controlSize(.large) } }
        .navigationTitle("Backup")
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                      allowedContentTypes: picking == .file ? [.folder, .data] : [.folder]) { [picking] result in
            guard case .success(let url) = result else { return }
            if url.hasDirectoryPath && picking != .file {
                Task {
                    do { setup = SetupFolder(url: url, existing: try await backup.existingBackup(in: url)) }
                    catch { problem = error.localizedDescription }
                }
            } else {
                restoreFile = SetupFolder(url: url)
            }
        }
        .sheet(item: $setup) { BackupSetupSheet(folder: $0) }
        .sheet(item: $restoreFile) { RestoreSheet(url: $0.url) }
        .confirmationDialog("Turn off backup?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) { backup.turnOff() }
        } message: {
            Text("The backup file stays in its folder, but it won't be updated.")
        }
        .alert("Backup", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }
}

private struct BackupSetupSheet: View {
    let folder: BackupView.SetupFolder
    @Environment(BackupManager.self) private var backup
    @Environment(\.dismiss) private var dismiss
    @State private var passphrase = ""
    @State private var again = ""
    @State private var startFresh = false
    @State private var error: String?

    private var restoring: Bool { folder.existing != nil && !startFresh }
    private var isReady: Bool { restoring ? !passphrase.isEmpty : passphrase.count >= 10 && passphrase == again }

    var body: some View {
        NavigationStack {
            LookForm {
                if let existing = folder.existing {
                    Section {
                        Picker("Backup found", selection: $startFresh) {
                            Text("Restore it, then keep backing up").tag(false)
                            Text("Start a new backup").tag(true)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text("Backup found from \(existing.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    } footer: {
                        Text("A backup from another install is kept in the folder under a new name. One made by this install is replaced.")
                    }
                }
                Section {
                    SecureField("Passphrase", text: $passphrase)
                        .textContentType(restoring ? .password : .newPassword)
                    if !restoring {
                        SecureField("Type it again", text: $again).textContentType(.newPassword)
                    }
                } footer: {
                    Text(restoring ? "The passphrase you used for this backup."
                         : "At least 10 characters. Save it in the Passwords app: without it nobody can open the backup, including you.")
                }
                if let error { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            .disabled(backup.isWorking)
            .navigationTitle(folder.url.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(backup.isWorking)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(backup.isWorking) }
                ToolbarItem(placement: .confirmationAction) {
                    if backup.isWorking { ProgressView() } else {
                        Button(restoring ? "Restore" : "Turn on", action: start).disabled(!isReady)
                    }
                }
            }
        }
    }

    private func start() {
        Task {
            do {
                if restoring { _ = try await backup.restore(from: folder.url, passphrase: passphrase) }
                try await backup.turnOn(folder: folder.url, passphrase: passphrase)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct RestoreSheet: View {
    let url: URL
    @Environment(BackupManager.self) private var backup
    @Environment(\.dismiss) private var dismiss
    @State private var passphrase = ""
    @State private var message: String?
    @State private var finished = false

    var body: some View {
        NavigationStack {
            LookForm {
                if !finished { SecureField("Passphrase", text: $passphrase).textContentType(.password) }
                if let message { Text(message) }
            }
            .disabled(backup.isWorking)
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { if !finished { Button("Cancel") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    if finished { Button("Done") { dismiss() } }
                    else if backup.isWorking { ProgressView() }
                    else { Button("Restore", action: restore).disabled(passphrase.isEmpty) }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func restore() {
        Task {
            do {
                let r = try await backup.restore(from: url, passphrase: passphrase)
                message = "Added \(r.added), updated \(r.updated), already up to date \(r.unchanged)."
                    + (r.missingPhotos > 0 ? " \(r.missingPhotos) photo or document file(s) couldn't be restored. If you picked a single file, restore again and pick its folder." : "")
                finished = true
            } catch { message = error.localizedDescription }
        }
    }
}
