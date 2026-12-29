import CryptoKit
import Foundation
import Observation
import SwiftData
import UIKit

/// Reads and writes the backup file and its photos in a folder.
enum BackupFolder {
    static let fileName = "Health Dash Backup.healthdash"

    /// Coordinated, so iCloud Drive downloads the file first when needed.
    static func read(_ folder: URL) throws -> Data? {
        let url = folder.appending(path: fileName)
        let placeholder = folder.appending(path: ".\(fileName).icloud")
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholder.path) else {
            // An unreachable folder must not look like an empty one.
            guard (try? url.deletingLastPathComponent().checkResourceIsReachable()) == true else { throw BackupError.noFolder }
            return nil
        }
        return try readFile(url)
    }

    static func readFile(_ url: URL) throws -> Data {
        var coordination: NSError?
        var result: Result<Data, Error> = .failure(BackupError.noFolder)
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { u in
            result = Result { try Data(contentsOf: u) }
        }
        if let coordination { throw coordination }
        return try result.get()
    }

    /// Replaces only a backup made by this install. Someone else's file is kept under a new name, or left alone.
    static func write(_ data: Data, to folder: URL, installID: UUID, setAsideOther: Bool) throws {
        if let old = try read(folder), (try? BackupFile.header(of: old).installID) != installID {
            guard setAsideOther else { throw BackupError.otherBackupInFolder }
            let kept = folder.appending(path: "Health Dash Backup (kept \(UUID().uuidString.prefix(8))).healthdash")
            try put(old, at: kept)
        }
        try put(data, at: folder.appending(path: fileName))
    }

    // Photos are separate files, so a new meal doesn't upload every old photo again.
    static func photoURL(_ id: UUID, in folder: URL, store: PhotoStore = .shared) -> URL {
        folder.appending(path: store.backupFolder, directoryHint: .isDirectory).appending(path: "\(id.uuidString).healthdashphoto")
    }

    static func writePhotos(_ ids: [UUID], from store: PhotoStore, to folder: URL, key: BackupKey, installID: UUID, all: Bool) throws {
        guard !ids.isEmpty else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: photoURL(ids[0], in: folder, store: store).deletingLastPathComponent(), withIntermediateDirectories: true)
        for id in ids {
            let url = photoURL(id, in: folder, store: store)
            let placeholder = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).icloud")
            if !all, fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholder.path) { continue }
            guard let photo = store.load(id) else { continue }
            try put(BackupFile.seal(photo, key: key, installID: installID), at: url)
        }
    }

    /// Returns how many photos couldn't be brought back.
    static func restorePhotos(_ ids: [UUID], from folder: URL, to store: PhotoStore, passphrase: String) -> Int {
        var keys: [Data: BackupKey] = [:]   // deriving a key is slow, and most photos share one
        var missing = 0
        for id in ids where !store.exists(id) {
            do {
                let file = try readFile(photoURL(id, in: folder, store: store))
                let header = try BackupFile.header(of: file)
                let key = try keys[header.salt] ?? .derive(passphrase, salt: header.salt, iterations: header.iterations)
                keys[header.salt] = key
                try store.save(BackupFile.open(file, key: key), id: id)
            } catch { missing += 1 }
        }
        return missing
    }

    private static func put(_ data: Data, at url: URL) throws {
        var coordination: NSError?
        var result: Result<Void, Error> = .failure(BackupError.noFolder)
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordination) { u in
            result = Result {
                try data.write(to: u, options: .atomic)
                guard try Data(contentsOf: u) == data else { throw BackupError.verifyFailed }
            }
        }
        if let coordination { throw coordination }
        try result.get()
    }
}

@Observable
@MainActor
final class BackupManager {
    private(set) var folderName: String?
    private(set) var lastBackup: Date?
    private(set) var lastError: String?
    private(set) var isWorking = false

    var isOn: Bool { folderName != nil }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let keychain = KeychainItem(account: "backup-key")

    private enum Keys {
        static let bookmark = "backupFolderBookmark"
        static let name = "backupFolderName"
        static let date = "backupLastDate"
        static let digest = "backupLastDigest"
        static let install = "backupInstallID"
    }

    private struct StoredKey: Codable { let key: Data; let salt: Data; let iterations: Int }

    init() {
        folderName = defaults.string(forKey: Keys.name)
        lastBackup = defaults.object(forKey: Keys.date) as? Date
    }

    private var installID: UUID {
        if let id = defaults.string(forKey: Keys.install).flatMap(UUID.init) { return id }
        let id = UUID()
        defaults.set(id.uuidString, forKey: Keys.install)
        return id
    }

    // MARK: Setting up

    /// The backup already in a folder, if there is one.
    func existingBackup(in folder: URL) async throws -> BackupHeader? {
        try await offMain { try Self.access(folder) { try BackupFolder.read(folder).map(BackupFile.header) } }
    }

    func turnOn(folder: URL, passphrase: String) async throws {
        isWorking = true
        defer { isWorking = false }
        let bookmark = try Self.access(folder) { try folder.bookmarkData() }
        let key = try await offMain { try BackupKey.derive(passphrase) }
        // Written before anything is saved, so a failed setup leaves the old one alone.
        try await write(to: folder, key: key, setAsideOther: true)
        let stored = StoredKey(key: key.key.withUnsafeBytes { Data($0) }, salt: key.salt, iterations: key.iterations)
        try keychain.save(JSONEncoder().encode(stored))
        defaults.set(bookmark, forKey: Keys.bookmark)
        defaults.set(folder.lastPathComponent, forKey: Keys.name)
        folderName = folder.lastPathComponent
        lastError = nil
    }

    /// Stops backing up. The file stays where it is.
    func turnOff() {
        keychain.delete()
        for k in [Keys.bookmark, Keys.name, Keys.date, Keys.digest] { defaults.removeObject(forKey: k) }
        folderName = nil
        lastBackup = nil
        lastError = nil
    }

    // MARK: Backing up

    func backUpNow() async {
        guard isOn, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            guard let raw = keychain.load(), let stored = try? JSONDecoder().decode(StoredKey.self, from: raw) else { throw BackupError.noKey }
            let key = BackupKey(key: SymmetricKey(data: stored.key), salt: stored.salt, iterations: stored.iterations)
            try await write(to: try resolveFolder(), key: key, setAsideOther: false)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Runs when you leave the app, and only if something changed.
    func backUpIfNeeded() async {
        guard isOn, !isWorking,
              let context = try? JournalDatabase.real.get().mainContext,
              let payload = try? BackupPayload(from: context),
              !payload.isEmpty,   // an empty journal must never replace a full backup on its own
              let data = try? payload.encoded(),
              Self.digest(data) != defaults.string(forKey: Keys.digest) else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        await backUpNow()
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }

    private func write(to folder: URL, key: BackupKey, setAsideOther: Bool) async throws {
        let journal = try BackupPayload(from: JournalDatabase.real.get().mainContext)
        let payload = try journal.encoded()
        let id = installID
        try await offMain {
            let file = try BackupFile.seal(payload, key: key, installID: id)
            try Self.access(folder) {
                // Photos first: the journal should never point to photos that aren't there yet.
                try BackupFolder.writePhotos(journal.photoIDs, from: .shared, to: folder, key: key, installID: id, all: setAsideOther)
                try BackupFolder.writePhotos(journal.documentIDs, from: .documents, to: folder, key: key, installID: id, all: setAsideOther)
                try BackupFolder.write(file, to: folder, installID: id, setAsideOther: setAsideOther)
            }
        }
        lastBackup = .now
        defaults.set(lastBackup, forKey: Keys.date)
        defaults.set(Self.digest(payload), forKey: Keys.digest)
    }

    // MARK: Restoring

    /// `url` is a backup file, or a folder that contains one.
    func restore(from url: URL, passphrase: String) async throws -> BackupPayload.RestoreResult {
        isWorking = true
        defer { isWorking = false }
        let data = try await offMain {
            let file = try Self.access(url) {
                url.hasDirectoryPath ? try BackupFolder.read(url) : try BackupFolder.readFile(url)
            }
            guard let file else { throw BackupError.notABackup }
            return try BackupFile.open(file, passphrase: passphrase)
        }
        guard let payload = try? JSONDecoder().decode(BackupPayload.self, from: data) else { throw BackupError.notABackup }
        var result = try payload.restore(into: JournalDatabase.real.get().mainContext)
        let folder = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
        result.missingPhotos = try await offMain {
            try Self.access(url) {
                BackupFolder.restorePhotos(payload.photoIDs, from: folder, to: .shared, passphrase: passphrase)
                    + BackupFolder.restorePhotos(payload.documentIDs, from: folder, to: .documents, passphrase: passphrase)
            }
        }
        return result
    }

    // MARK: Helpers

    private func resolveFolder() throws -> URL {
        guard let bookmark = defaults.data(forKey: Keys.bookmark) else { throw BackupError.noFolder }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { throw BackupError.noFolder }
        if stale, let fresh = try? Self.access(url, { try url.bookmarkData() }) { defaults.set(fresh, forKey: Keys.bookmark) }
        return url
    }

    private nonisolated static func access<T>(_ url: URL, _ work: () throws -> T) throws -> T {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try work()
    }

    private func offMain<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async { c.resume(with: Result { try work() }) }
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// One secret, on this iPhone only.
struct KeychainItem {
    let account: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.healthdash.personal",
         kSecAttrAccount as String: account]
    }

    func save(_ data: Data) throws {
        delete()
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    func load() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    func delete() { SecItemDelete(query as CFDictionary) }
}
