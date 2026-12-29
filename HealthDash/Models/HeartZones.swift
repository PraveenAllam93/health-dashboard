import Foundation
import SwiftUI

struct HeartZone: Identifiable, Hashable {
    let number: Int
    let lower: Int
    let upper: Int?
    var seconds: TimeInterval = 0

    var id: Int { number }

    var title: String {
        ["Warm-up", "Easy", "Aerobic", "Threshold", "Maximum"][max(0, min(4, number - 1))]
    }

    var color: Color {
        [Color(red: 0.40, green: 0.70, blue: 1.00),
         Color(red: 0.20, green: 0.80, blue: 0.45),
         Color(red: 1.00, green: 0.80, blue: 0.15),
         Color(red: 1.00, green: 0.50, blue: 0.15),
         Color(red: 0.95, green: 0.20, blue: 0.25)][max(0, min(4, number - 1))]
    }

    var rangeText: String {
        if let upper { return "\(lower)–\(upper) bpm" }
        return "\(lower)+ bpm"
    }
}

/// Five zones as a share of maximum heart rate: 50–60, 60–70, 70–80, 80–90 and 90%+.
enum HeartZones {
    static let fractions: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9]

    static func zones(maxHR: Int) -> [HeartZone] {
        (0..<5).map { i in
            let lower = Int((Double(maxHR) * fractions[i]).rounded())
            let upper: Int? = i < 4 ? Int((Double(maxHR) * fractions[i + 1]).rounded()) - 1 : nil
            return HeartZone(number: i + 1, lower: lower, upper: upper)
        }
    }

    /// Time spent in each zone. Each reading counts until the next one, up to `maxGap` seconds.
    static func timeInZones(_ samples: [HeartRateSample], maxHR: Int, maxGap: TimeInterval = 30) -> [HeartZone] {
        var result = zones(maxHR: maxHR)
        guard samples.count > 1 else { return result }
        let sorted = samples.sorted { $0.date < $1.date }
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let dt = min(b.date.timeIntervalSince(a.date), maxGap)
            guard dt > 0 else { continue }
            if let index = result.lastIndex(where: { a.bpm >= Double($0.lower) }) {
                result[index].seconds += dt
            }
        }
        return result
    }
}
