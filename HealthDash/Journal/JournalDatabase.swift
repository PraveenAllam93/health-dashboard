import Foundation
import SwiftData

/// The on-phone database for everything you type in yourself.
enum JournalDatabase {
    static let schema = Schema([GymSession.self, GymExercise.self, GymSet.self, FoodEntry.self, BodyEntry.self, HealthDocument.self, LabResult.self])

    /// Kept as a Result so a database that can't open shows a message. It is never wiped or replaced.
    static let real: Result<ModelContainer, Error> = Result {
        let folder = URL.applicationSupportDirectory.appending(path: "Journal", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        let config = ModelConfiguration(schema: schema, url: folder.appending(path: "journal.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: config)
    }

    /// Made-up logs live in memory only, so they can never mix with yours or reach a backup.
    @MainActor static let demo: Result<ModelContainer, Error> = Result {
        let container = try inMemory()
        DemoJournal.fill(container.mainContext)
        return container
    }

    static func inMemory() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations:
            ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }
}
