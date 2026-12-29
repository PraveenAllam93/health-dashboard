import SwiftUI

/// One small family of colours for the whole app: pink, violet, mint, amber and blue.
enum Theme {
    static let pink = pair((0.87, 0.13, 0.46), (1.00, 0.36, 0.65))
    static let violet = pair((0.44, 0.26, 0.90), (0.68, 0.54, 1.00))
    static let mint = pair((0.00, 0.58, 0.47), (0.25, 0.85, 0.70))
    static let amber = pair((0.85, 0.47, 0.02), (1.00, 0.73, 0.28))
    static let blue = pair((0.13, 0.40, 0.92), (0.45, 0.66, 1.00))

    static let move = pink, exercise = violet, stand = mint
    static let steps = amber, distance = blue, energy = pink
    static let heart = pink, hrv = violet, walkingHeart = amber, vo2 = mint
    static let sleep = blue, workouts = mint, food = amber
    static let strength = pink, record = amber

    /// A darker shade for light backgrounds and a lighter one for dark.
    private static func pair(_ light: (CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(UIColor { t in
            let c = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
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

/// Plain in the minimal themes, moving pixel art in Trippy.
struct PageBackground: View {
    let tint: Color
    @Environment(\.isTrippy) private var trippy

    var body: some View {
        Group {
            if trippy { PixelBackground() } else { Color(.systemBackground) }
        }
        .ignoresSafeArea()
    }
}
