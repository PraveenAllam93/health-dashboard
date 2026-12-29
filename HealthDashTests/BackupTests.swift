import Foundation
import SwiftData
import Testing
@testable import HealthDash

@MainActor
struct BackupTests {
    private func key(_ pass: String = "correct horse") throws -> BackupKey { try .derive(pass, iterations: 1_000) }

    private func sample(_ context: ModelContext) throws -> GymSession {
        let s = GymLibrary.newSession(in: context)
        s.title = "Push"
        s.notes = "Felt strong 💪"
        s.workoutID = UUID()
        GymLibrary.add("Bench press", muscle: .chest, to: s, history: [], in: context)
        let set = try #require(s.orderedExercises.first?.orderedSets.first)
        set.reps = 5; set.weight = 62.5; set.isDone = true
        GymLibrary.finish(s, in: context)
        return s
    }

    @Test func roundTripThroughEncryption() throws {
        let a = try JournalDatabase.inMemory(), b = try JournalDatabase.inMemory()
        _ = try sample(a.mainContext)
        let payload = try BackupPayload(from: a.mainContext)
        let file = try BackupFile.seal(payload.encoded(), key: key(), installID: UUID())
        #expect(file.range(of: Data("Bench".utf8)) == nil)
        let opened = try JSONDecoder().decode(BackupPayload.self, from: BackupFile.open(file, passphrase: "correct horse"))
        #expect(try opened.restore(into: b.mainContext) == .init(added: 1))
        #expect(try BackupPayload(from: b.mainContext) == payload)
        #expect(try opened.restore(into: b.mainContext) == .init(unchanged: 1))
    }

    @Test func wrongPassphraseAndDamageAreRejected() throws {
        let file = try BackupFile.seal(Data("secret".utf8), key: key(), installID: UUID())
        #expect(throws: BackupError.wrongPassphrase) { try BackupFile.open(file, passphrase: "wrong horse") }
        var damaged = file
        damaged[damaged.count - 1] ^= 1
        #expect(throws: BackupError.wrongPassphrase) { try BackupFile.open(damaged, passphrase: "correct horse") }
        #expect(throws: BackupError.notABackup) { try BackupFile.open(Data("hello, not a backup".utf8), passphrase: "x") }
        #expect(throws: BackupError.notABackup) { try BackupFile.open(file.prefix(20), passphrase: "x") }
    }

    @Test func restoreKeepsNewerAndExtraLogs() throws {
        let container = try JournalDatabase.inMemory()   // must outlive its context
        defer { withExtendedLifetime(container) {} }
        let context = container.mainContext
        let s = try sample(context)
        let old = try BackupPayload(from: context)
        s.title = "Edited later"; s.touch()
        let extra = try sample(context)
        #expect(try old.restore(into: context) == .init(unchanged: 1))
        #expect(s.title == "Edited later")
        let newer = try BackupPayload(from: context)
        s.title = "Stale"; s.updatedAt = .distantPast
        #expect(try newer.restore(into: context) == .init(updated: 1, unchanged: 1))
        #expect(s.title == "Edited later")
        #expect(s.orderedExercises.count == 1)
        #expect(try context.fetch(FetchDescriptor<GymSession>()).contains { $0.id == extra.id })
        #expect(try context.fetchCount(FetchDescriptor<GymSet>()) == 2)   // no orphans
    }

    @Test func anotherInstallsBackupIsNeverOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        #expect(throws: BackupError.noFolder) { try BackupFolder.read(folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try BackupFolder.read(folder) == nil)

        let mine = UUID(), other = UUID()
        let theirs = try BackupFile.seal(Data("theirs".utf8), key: key(), installID: other)
        let ours = try BackupFile.seal(Data("ours".utf8), key: key(), installID: mine)
        try BackupFolder.write(theirs, to: folder, installID: other, setAsideOther: false)
        #expect(throws: BackupError.otherBackupInFolder) { try BackupFolder.write(ours, to: folder, installID: mine, setAsideOther: false) }
        #expect(try BackupFolder.read(folder) == theirs)

        try BackupFolder.write(ours, to: folder, installID: mine, setAsideOther: true)
        try BackupFolder.write(ours, to: folder, installID: mine, setAsideOther: false)
        #expect(try BackupFolder.read(folder) == ours)
        let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("kept") }
        #expect(try kept.map { try Data(contentsOf: $0) } == [theirs])
    }
}
