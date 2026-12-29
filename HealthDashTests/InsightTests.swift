import Foundation
import Testing
@testable import HealthDash

struct InsightTests {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }

    /// Days of repeatable noise, with an optional link between sleep and HRV.
    private func days(_ count: Int = 200, seed: UInt64 = 1, link: Double = 0, drift: Double = 0) -> [DayRecord] {
        var r = SeededRandom(seed: seed)
        return (0..<count).map { i in
            var d = DayRecord(date: Date(timeIntervalSinceReferenceDate: Double(i) * 86_400))
            let sleep = Double.random(in: 5.5...8.5, using: &r)
            d.sleep = sleep
            d.hrv = 50 + link * (sleep - 7) + drift * Double(i) + Double.random(in: -8...8, using: &r)
            d.resting = 60 + Double.random(in: -3...3, using: &r)
            d.steps = 8000 + Double.random(in: -3000...3000, using: &r)
            d.bedtime = Double.random(in: 4.5...7.5, using: &r)
            d.deepRemShare = Double.random(in: 0.3...0.5, using: &r)
            if Double.random(in: 0...1, using: &r) < 0.4 {
                d.sessions = [.init(type: "Cricket", minutes: 60, effort: Double.random(in: 15...45, using: &r), endHour: Double.random(in: 8...21, using: &r))]
            }
            return d
        }
    }

    @Test func findsARealLink() throws {
        let found = InsightEngine.discoveries(days(link: 6), calendar: calendar).shown
        let hrv = try #require(found.first)
        #expect(hrv.id == "short-hrv")
        #expect(hrv.a.mean < hrv.b.mean)
        #expect(hrv.title.contains("lower"))
    }

    @Test func pureNoiseRarelyShowsAnything() {
        var shown = 0, checked = 0
        for seed in 1...60 {
            let r = InsightEngine.discoveries(days(seed: UInt64(seed) * 97), calendar: calendar)
            shown += r.shown.count
            checked += r.checked
        }
        #expect(checked > 500)
        print("NOISE shown \(shown) of \(checked)")
        #expect(Double(shown) / Double(checked) < 0.01)
    }

    @Test func slowDriftIsNotAPattern() {
        // Sleep shortens over the year while HRV rises. Without the local comparison this looks like a strong link.
        var data = days(300, seed: 5, drift: 0.12)
        for i in data.indices { data[i].sleep = data[i].sleep! - Double(i) * 0.006 }
        #expect(!InsightEngine.discoveries(data, calendar: calendar).shown.contains { $0.id == "short-hrv" })
    }

    @Test func tooFewDaysShowsNothing() {
        let a = InsightEngine.analyze(days(12, link: 10), calendar: calendar)
        #expect(a.discoveries.isEmpty && a.readiness == nil && a.story == nil && a.load.points.isEmpty)
        #expect(InsightEngine.analyze([], calendar: calendar) == Analysis())
    }

    @Test func readinessFollowsYourOwnNormal() throws {
        var data = days()
        let mean = { (v: [Double]) in v.reduce(0, +) / Double(v.count) }
        let before = data.dropLast().suffix(60)
        data[199].hrv = mean(before.compactMap(\.hrv)); data[199].sleep = mean(before.compactMap(\.sleep)); data[199].resting = mean(before.compactMap(\.resting))
        #expect((45...55).contains(try #require(InsightEngine.readiness(data)).score))
        data[199].hrv = 30; data[199].sleep = 4; data[199].resting = 70
        let bad = try #require(InsightEngine.readiness(data))
        #expect(bad.score < 20)
        #expect(bad.parts.first { $0.metric == .resting }!.push < 0)
        data[199].sleep = nil; data[199].resting = nil
        #expect(InsightEngine.readiness(data) == nil)
    }

    @Test func loadComparesAWeekWithFour() {
        var data = days(60)
        for i in data.indices { data[i].sessions = [.init(type: "Run", minutes: 30, effort: 10, endHour: 8)] }
        #expect(InsightEngine.load(data).ratio == 1)
        for i in 52..<59 { data[i].sessions = [.init(type: "Run", minutes: 60, effort: 20, endHour: 8)] }
        #expect(InsightEngine.load(data).ratio == 1.6)
    }

    @Test func effortUsesHeartRate() {
        #expect(DayRecord.effort(minutes: 60, averageHR: 120, resting: 60, maxHR: 180) == 30)
        #expect(DayRecord.effort(minutes: 60, averageHR: nil, resting: 60, maxHR: 180) == 30)
        #expect(DayRecord.effort(minutes: 60, averageHR: 300, resting: 60, maxHR: 180) == 60)
    }
}
