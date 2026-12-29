import SwiftUI

// Health Dash's own look: numbers drawn as blocks. Quiet in Light and Dark, loud in Trippy.

/// A goal as a strip of blocks. Past the goal, the extra blocks turn solid ink.
struct PixelMeter: View {
    let progress: Double
    let color: Color
    var columns = 30
    var rows = 2

    var body: some View {
        Canvas { context, size in
            let gap: CGFloat = 2, cell = (size.width + gap) / CGFloat(columns) - gap
            let total = columns * rows
            let filled = Int((min(1, max(0, progress)) * Double(total)).rounded())
            let extra = Int((min(1, max(0, progress - 1)) * Double(total)).rounded())
            for i in 0..<total {   // fills column by column
                let rect = CGRect(x: CGFloat(i / rows) * (cell + gap), y: CGFloat(i % rows) * (cell + gap), width: cell, height: cell)
                context.fill(Path(rect), with: .color(i < extra ? .primary : i < filled ? color : color.opacity(0.14)))
            }
        }
        .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Small columns of blocks, the last one in full colour.
struct PixelColumns: View {
    let values: [Double]
    let tint: Color
    var rows = 5

    var body: some View {
        Canvas { context, size in
            guard let top = values.max(), top > 0 else { return }
            let gap: CGFloat = 1.5, cell = (size.height + gap) / CGFloat(rows) - gap
            let step = min((size.width + gap) / CGFloat(values.count), cell * 2 + gap * 2)
            let left = size.width - step * CGFloat(values.count) + gap
            for (x, v) in values.enumerated() {
                let count = v > 0 ? max(1, Int((v / top * Double(rows)).rounded())) : 0
                for y in 0..<count {
                    let rect = CGRect(x: left + CGFloat(x) * step, y: size.height - CGFloat(y + 1) * (cell + gap) + gap, width: step - gap, height: cell)
                    context.fill(Path(rect), with: .color(x == values.count - 1 ? tint : tint.opacity(0.4)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 100 blocks, filled from the bottom. The line across the middle is your normal.
struct PixelScore: View {
    let score: Int
    let color: Color
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Grid10(shown: shown, color: color)
            .frame(width: 98, height: 98)
            .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { shown = Double(score) } }
            .onChange(of: score) { withAnimation(reduceMotion ? nil : .easeOut) { shown = Double(score) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Readiness \(score) of 100. 50 is your normal.")
    }

    private struct Grid10: View, Animatable {
        var shown: Double
        let color: Color
        var animatableData: Double { get { shown } set { shown = newValue } }

        var body: some View {
            Canvas { context, size in
                let step = size.width / 10, cell = step - 2
                for i in 0..<100 {
                    let rect = CGRect(x: CGFloat(i % 10) * step, y: size.height - CGFloat(i / 10 + 1) * step + 1, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(Double(i) < shown ? color : color.opacity(0.13)))
                }
                context.fill(Path(CGRect(x: -4, y: size.height / 2 - 1, width: size.width + 6, height: 2)), with: .color(.primary))
            }
        }
    }
}

/// Shares of a whole as coloured blocks.
struct PixelShare: View {
    let parts: [(value: Double, color: Color)]
    var columns = 40
    var rows = 4

    var body: some View {
        Canvas { context, size in
            let total = parts.reduce(0) { $0 + $1.value }
            guard total > 0 else { return }
            let gap: CGFloat = 2, cell = (size.width + gap) / CGFloat(columns) - gap, count = columns * rows
            var part = 0, limit = parts[0].value
            for i in 0..<count {
                let at = (Double(i) + 0.5) / Double(count) * total
                while at > limit, part < parts.count - 1 { part += 1; limit += parts[part].value }
                let rect = CGRect(x: CGFloat(i / rows) * (cell + gap), y: CGFloat(i % rows) * (cell + gap), width: cell, height: cell)
                context.fill(Path(rect), with: .color(parts[part].color))
            }
        }
        .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// How your days are spread out, with a marker at their average.
struct PixelSpread: View {
    let values: [Double]
    let mean: Double
    let domain: ClosedRange<Double>
    let color: Color

    var body: some View {
        Canvas { context, size in
            let columns = 44, rows = 7
            let step = size.width / CGFloat(columns), cell = step - 1.5
            let span = domain.upperBound - domain.lowerBound
            guard span > 0 else { return }
            var bins = [Int](repeating: 0, count: columns)
            for v in values { bins[min(columns - 1, max(0, Int((v - domain.lowerBound) / span * Double(columns))))] += 1 }
            let top = Double(max(1, bins.max() ?? 1)), scale = min(1, Double(rows) / top)
            for (x, n) in bins.enumerated() where n > 0 {
                for y in 0..<max(1, Int((Double(n) * scale).rounded())) {
                    context.fill(Path(CGRect(x: CGFloat(x) * step, y: size.height - CGFloat(y + 1) * step, width: cell, height: cell)), with: .color(color))
                }
            }
            let x = (mean - domain.lowerBound) / span * size.width
            context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(.primary))
        }
        .aspectRatio(44 / 7.6, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

extension Font {
    /// The app's number and title style.
    static func wide(_ style: Font.TextStyle, _ weight: Font.Weight = .semibold) -> Font {
        .system(style).weight(weight).width(.expanded)
    }
}
