import Foundation
import ImageIO
import SwiftData
import Testing
import UIKit
@testable import HealthDash

struct FoodAITests {
    private func reply(_ content: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
    }
    private func meal(isFood: Bool = true, kcal: Double = 500, low: Double = 400, high: Double = 650) -> String {
        "{\"is_food\":\(isFood),\"name\":\"Dal and rice\",\"items\":[{\"name\":\"Rice\",\"grams\":200,\"kcal\":260}],\"kcal\":\(kcal),\"kcal_low\":\(low),\"kcal_high\":\(high),\"protein_g\":18,\"carbs_g\":80,\"fat_g\":12,\"note\":\"Oil\"}"
    }

    @Test func requestCarriesPrivacyRulesAndNothingElse() throws {
        let body = try OpenRouter.body(photo: Data([1, 2, 3]), hint: " 2 rotis ", model: "m/x")
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(json.keys) == ["model", "messages", "response_format", "max_tokens", "provider"])
        let provider = try #require(json["provider"] as? [String: Any])
        #expect(provider["zdr"] as? Bool == true)
        #expect(provider["data_collection"] as? String == "deny")
        let user = try #require((json["messages"] as? [[String: Any]])?.last?["content"] as? [[String: Any]])
        #expect(user.count == 2)
        #expect(user[0]["text"] as? String == "Estimate this meal. Description: 2 rotis")
    }

    @Test func readsGoodAnswersAndRejectsBadOnes() throws {
        #expect(try OpenRouter.parse(reply(meal()), status: 200).kcal == 500)
        #expect(throws: OpenRouter.Problem.notFood) { try OpenRouter.parse(reply(meal(isFood: false)), status: 200) }
        #expect(throws: OpenRouter.Problem.unclear) { try OpenRouter.parse(reply(meal(kcal: 900)), status: 200) }
        #expect(throws: OpenRouter.Problem.unclear) { try OpenRouter.parse(reply("sorry"), status: 200) }
        #expect(throws: OpenRouter.Problem.noPrivateProvider) { try OpenRouter.parse(Data(), status: 404) }
        #expect(throws: OpenRouter.Problem.badKey) { try OpenRouter.parse(Data(), status: 401) }
    }
}

struct PhotoTests {
    @Test func shrinkingCutsSizeAndRemovesLocation() throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: format).image { c in
            for i in 0..<600 {
                UIColor(hue: CGFloat(i % 37) / 37, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                c.fill(CGRect(x: (i * 131) % 3000, y: (i * 77) % 2000, width: 160, height: 120))
            }
        }
        let out = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(big.cgImage), [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 17.4, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
        func info(_ d: Data) -> [CFString: Any] {
            CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any] ?? [:]
        }
        #expect(info(out as Data)[kCGImagePropertyGPSDictionary] != nil)
        let small = try PhotoTools.shrink(out as Data)
        #expect(small.count <= PhotoTools.targetBytes)
        #expect(info(small)[kCGImagePropertyPixelWidth] as? Int == 1024)
        #expect(info(small)[kCGImagePropertyGPSDictionary] == nil)
        #expect(throws: PhotoTools.Problem.self) { try PhotoTools.shrink(Data("nope".utf8)) }
    }

    @Test func photosSurviveBackupAndOnlyNewOnesAreWritten() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = PhotoStore(folder: root.appending(path: "a")), b = PhotoStore(folder: root.appending(path: "b")), backup = root.appending(path: "backup")
        let id = UUID(), lost = UUID(), photo = Data("photo".utf8)
        try a.save(photo, id: id)
        let key = try BackupKey.derive("correct horse", iterations: 1_000)
        try BackupFolder.writePhotos([id], from: a, to: backup, key: key, installID: UUID(), all: false)
        let first = try Data(contentsOf: BackupFolder.photoURL(id, in: backup))
        try BackupFolder.writePhotos([id], from: a, to: backup, key: key, installID: UUID(), all: false)
        #expect(try Data(contentsOf: BackupFolder.photoURL(id, in: backup)) == first)
        #expect(first.range(of: photo) == nil)
        #expect(BackupFolder.restorePhotos([id, lost], from: backup, to: b, passphrase: "correct horse") == 1)
        #expect(b.load(id) == photo)
    }
}

@MainActor
struct FoodLogTests {
    @Test func mealsAreBackedUpAndOldBackupsStillOpen() throws {
        let a = try JournalDatabase.inMemory(), b = try JournalDatabase.inMemory()
        let food = FoodEntry(); food.name = "Dosa"; food.kcal = 300; food.photoID = UUID()
        a.mainContext.insert(food)
        let payload = try BackupPayload(from: a.mainContext)
        #expect(!payload.isEmpty)
        #expect(try payload.restore(into: b.mainContext) == .init(added: 1))
        #expect(try BackupPayload(from: b.mainContext) == payload)
        #expect(try JSONDecoder().decode(BackupPayload.self, from: Data("{\"sessions\":[]}".utf8)).isEmpty)
    }

    @Test func daysAddUp() throws {
        let container = try JournalDatabase.inMemory()
        defer { withExtendedLifetime(container) {} }
        let now = Date.now
        let foods = [200.0, 300].map { k in let f = FoodEntry(date: now); f.kcal = k; container.mainContext.insert(f); return f }
        #expect(FoodDay.group(foods).values.map(\.kcal) == [500])
    }
}
