import Foundation
import PDFKit
import SwiftData
import Testing
import UIKit
@testable import HealthDash

@MainActor
struct RecordTests {
    private func point(_ day: Double, _ value: Double, own: Bool = true) -> BodyPoint {
        BodyPoint(date: Date(timeIntervalSinceReferenceDate: day * 86_400 + 3600), value: value, isOwn: own)
    }
    private func photo(_ size: CGSize = CGSize(width: 3000, height: 4000)) -> Data {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.9) { c in
            UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: size))
            for i in 0..<60 { ("Haemoglobin 14.\(i) g/dL" as NSString).draw(at: CGPoint(x: 200, y: 60 * i + 100), withAttributes: [.font: UIFont.systemFont(ofSize: 42)]) }
        }
    }

    @Test func yourOwnReadingWinsOnTheSameDay() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt
        let health = [ChartPoint(date: point(1, 0).date + 7200, value: 80), ChartPoint(date: point(2, 0).date, value: 79)]
        let merged = BodyMath.merge(health: health, own: [point(1, 81), point(0, 82)], calendar: utc)
        #expect(merged.map(\.value) == [82, 81, 79])
        #expect(merged.map(\.isOwn) == [true, true, false])
    }

    @Test func trendNeedsEnoughReadings() throws {
        let falling = (0..<10).map { point(Double($0) * 5, 80 - Double($0) * 5 / 7 * 0.5) }
        #expect(abs(try #require(BodyMath.weeklyTrend(falling)) + 0.5) < 0.001)
        #expect(BodyMath.weeklyTrend(Array(falling.prefix(4))) == nil)
        #expect(BodyMath.weeklyTrend((0..<10).map { point(Double($0), 80) }) == nil)   // only ten days
        let change = try #require(BodyMath.change(falling))
        #expect(abs(change.amount + 30.0 / 7 * 0.5) < 0.001)
        #expect(BodyMath.change([point(0, 80), point(200, 70)]) == nil)   // too long ago to call it recent
        #expect(BodyMath.change([]) == nil && BodyMath.weeklyTrend([]) == nil)
    }

    @Test func photosBecomeSmallPDFsAndPDFsStayTheSame() throws {
        let pdf = try DocumentTools.pdf(pages: [photo(), photo()])
        #expect(PDFDocument(data: pdf)?.pageCount == 2)
        print("PDFSIZE", pdf.count)
        #expect(pdf.count < 2_500_000)
        #expect(try DocumentTools.pdf(from: pdf) == pdf)
        #expect(PDFDocument(data: try DocumentTools.pdf(from: photo()))?.pageCount == 1)
        #expect(throws: DocumentTools.Problem.unreadable) { try DocumentTools.pdf(from: Data("hello".utf8)) }
        #expect(throws: DocumentTools.Problem.unreadable) { try DocumentTools.pdf(from: Data("%PDF broken".utf8)) }
    }

    @Test func backupBringsBackBodyAndDocuments() throws {
        let a = try JournalDatabase.inMemory(), b = try JournalDatabase.inMemory()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root); withExtendedLifetime((a, b)) {} }
        let phone = PhotoStore(folder: root.appending(path: "a"), ext: "pdf", backupFolder: "Docs")
        let newPhone = PhotoStore(folder: root.appending(path: "b"), ext: "pdf", backupFolder: "Docs")
        let cloud = root.appending(path: "cloud", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)

        a.mainContext.insert(BodyEntry(.waist, value: 85.5))
        let doc = HealthDocument(title: "Blood test", kind: .bloodTest)
        let id = UUID(); doc.fileID = id; doc.notes = "Ask about iron"
        a.mainContext.insert(doc)
        a.mainContext.insert(LabResult(testID: "hb", value: 14.2, unit: "g/dL", low: 13, high: 17, documentID: doc.id))
        try phone.save(Data("%PDF secret".utf8), id: id)

        let payload = try BackupPayload(from: a.mainContext)
        #expect(!payload.isEmpty && payload.documentIDs == [id])
        let key = try BackupKey.derive("correct horse", iterations: 1_000)
        try BackupFolder.writePhotos(payload.documentIDs, from: phone, to: cloud, key: key, installID: UUID(), all: false)
        let stored = try Data(contentsOf: BackupFolder.photoURL(id, in: cloud, store: phone))
        #expect(stored.range(of: Data("secret".utf8)) == nil)

        let opened = try JSONDecoder().decode(BackupPayload.self, from: payload.encoded())
        #expect(try opened.restore(into: b.mainContext) == .init(added: 3))
        #expect(try BackupPayload(from: b.mainContext) == payload)
        #expect(try opened.restore(into: b.mainContext) == .init(unchanged: 3))
        #expect(BackupFolder.restorePhotos([id], from: cloud, to: newPhone, passphrase: "correct horse") == 0)
        #expect(newPhone.load(id) == Data("%PDF secret".utf8))
    }

    @Test func olderBackupsStillOpen() throws {
        let old = try JSONDecoder().decode(BackupPayload.self, from: Data("{\"sessions\":[]}".utf8))
        #expect(old.isEmpty && old.documentIDs.isEmpty)
    }

    /// The logs already on your iPhone must survive the update.
    @Test func databaseFromTheLastVersionOpens() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "journal.store")
        try autoreleasepool {
            let before = Schema([GymSession.self, GymExercise.self, GymSet.self, FoodEntry.self])
            let c = try ModelContainer(for: before, configurations: ModelConfiguration(schema: before, url: url, cloudKitDatabase: .none))
            let s = GymLibrary.newSession(in: c.mainContext)
            GymLibrary.add("Lat pulldown", muscle: .lats, to: s, history: [], in: c.mainContext)
            s.orderedExercises.first?.orderedSets.first?.reps = 15
            try c.mainContext.save()
        }
        let c = try ModelContainer(for: JournalDatabase.schema, configurations: ModelConfiguration(schema: JournalDatabase.schema, url: url, cloudKitDatabase: .none))
        defer { withExtendedLifetime(c) {} }
        let s = try #require(c.mainContext.fetch(FetchDescriptor<GymSession>()).first)
        #expect(s.orderedExercises.first?.orderedSets.first?.reps == 15)
        c.mainContext.insert(BodyEntry(.weight, value: 76))
        try c.mainContext.save()
        #expect(try c.mainContext.fetchCount(FetchDescriptor<BodyEntry>()) == 1)
    }

    @Test func aSessionWithOnlyNotesIsKept() throws {
        let c = try JournalDatabase.inMemory()
        defer { withExtendedLifetime(c) {} }
        let s = GymLibrary.newSession(in: c.mainContext)
        s.notes = "Cycling 15 min"
        #expect(GymLibrary.finish(s, in: c.mainContext))
        #expect(s.isFinished)
        let blank = GymLibrary.newSession(in: c.mainContext)
        blank.notes = "  \n"
        #expect(!GymLibrary.finish(blank, in: c.mainContext))
        #expect(try c.mainContext.fetchCount(FetchDescriptor<GymSession>()) == 1)
    }
}
