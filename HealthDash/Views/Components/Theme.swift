import SwiftUI

enum Theme {
    static let move = Color(red: 0.98, green: 0.10, blue: 0.33)
    static let exercise = Color(red: 0.45, green: 0.85, blue: 0.05)
    static let stand = Color(red: 0.05, green: 0.82, blue: 0.95)
    static let steps = Color(red: 1.00, green: 0.55, blue: 0.10)
    static let distance = Color(red: 0.20, green: 0.55, blue: 1.00)
    static let energy = move
    static let heart = Color(red: 0.95, green: 0.20, blue: 0.30)
    static let hrv = Color(red: 0.60, green: 0.40, blue: 0.95)
    static let walkingHeart = Color(red: 1.00, green: 0.40, blue: 0.55)
    static let vo2 = Color(red: 0.10, green: 0.75, blue: 0.70)
    static let sleep = Color(red: 0.35, green: 0.35, blue: 0.95)
    static let workouts = Color(red: 0.20, green: 0.78, blue: 0.40)
}

enum Fmt {
    static func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    static func compact(_ value: Double) -> String {
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }
}

/// Tinted glow behind every dashboard page.
struct PageBackground: View {
    let tint: Color

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 360)
        }
        .ignoresSafeArea()
    }
}
