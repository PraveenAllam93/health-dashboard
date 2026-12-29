import SwiftUI

/// Front and back figures, coloured by how many sets each muscle got.
struct BodyMap: View {
    let sets: [Muscle: Double]
    @Binding var selected: Muscle?

    var body: some View {
        HStack(spacing: 12) {
            figure(.front, "Front")
            figure(.back, "Back")
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Body map")
        .accessibilityValue(Muscle.allCases.map { "\($0.name), \(Fmt.number(sets[$0] ?? 0)) sets" }.joined(separator: ". "))
    }

    private func figure(_ side: BodyShape.Side, _ title: String) -> some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let scale = min(geo.size.width / BodyShape.size.width, geo.size.height / BodyShape.size.height)
                let place = CGAffineTransform(translationX: (geo.size.width - BodyShape.size.width * scale) / 2, y: 0).scaledBy(x: scale, y: scale)
                Canvas { context, _ in
                    let body = BodyShape.outline.applying(place)
                    context.fill(body, with: .color(Color(.tertiarySystemFill)))
                    for (muscle, path) in BodyShape.muscles(side) {
                        let p = path.applying(place)
                        context.fill(p, with: .color(Self.color(sets[muscle] ?? 0)))
                        context.stroke(p, with: .color(selected == muscle ? .primary : Color(.systemBackground)),
                                       lineWidth: selected == muscle ? 2 : 1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    let point = location.applying(place.inverted())
                    let hit = BodyShape.muscles(side).first { $0.path.contains(point) }
                        ?? BodyShape.muscles(side).first { $0.path.strokedPath(.init(lineWidth: 6)).contains(point) }
                    withAnimation(.snappy) { selected = hit?.muscle == selected ? nil : hit?.muscle }
                }
            }
            .aspectRatio(BodyShape.size.width / BodyShape.size.height, contentMode: .fit)
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    static let steps: [(from: Double, label: String, opacity: Double)] = [(0.5, "1–4", 0.35), (4.5, "5–9", 0.65), (9.5, "10+", 1)]

    static func color(_ sets: Double) -> Color {
        guard let step = steps.last(where: { sets >= $0.from }) else { return Color(.systemFill) }
        return Theme.strength.opacity(step.opacity)
    }
}

struct BodyMapLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            key(Color(.systemFill), "None")
            ForEach(BodyMap.steps, id: \.label) { key(Theme.strength.opacity($0.opacity), $0.label) }
            Spacer(minLength: 0)
            Text("sets").foregroundStyle(.secondary)
        }
        .font(.caption2)
        .accessibilityHidden(true)
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(text)
        }
    }
}

/// Drawn on a 100 × 210 grid. Points give the right half as (distance from the middle, y); the left is mirrored.
enum BodyShape {
    enum Side { case front, back }
    static let size = CGSize(width: 100, height: 210)
    private typealias P = (CGFloat, CGFloat)

    static let outline: Path = {
        let half: [P] = [(4.6, 22), (5.2, 30), (12, 34), (20, 36.5), (25.5, 42.5), (27.5, 52), (29.5, 62), (31.5, 72), (34, 84),
                         (36, 95), (38.5, 102), (37, 109), (33.8, 108), (32, 99), (29, 90), (25.5, 79), (22.8, 69), (20.4, 58),
                         (18.8, 67), (16.8, 79), (17, 88), (19, 97), (20.2, 108), (19.6, 121), (17.6, 134), (15.6, 145), (16.2, 158),
                         (14.6, 172), (12, 186), (11.8, 195), (14, 201), (11.5, 204.5), (5.5, 204), (5.2, 194), (4.8, 182),
                         (4.4, 168), (4.8, 156), (4.6, 145), (3.6, 131), (2, 117)]
        let right = half.map { CGPoint(x: 50 + $0.0, y: $0.1) }
        let left = half.reversed().map { CGPoint(x: 50 - $0.0, y: $0.1) }
        var path = smooth(right + [CGPoint(x: 50, y: 111)] + left)
        path.addEllipse(in: CGRect(x: 41.5, y: 3, width: 17, height: 23))
        return path
    }()

    static func muscles(_ side: Side) -> [(muscle: Muscle, path: Path)] { side == .front ? front : back }

    private static let shoulder: [P] = [(14, 36.6), (20, 37.8), (24.6, 43), (26, 51), (22.4, 53), (20.2, 47), (17.6, 41)]
    private static let upperArm: [P] = [(21.6, 55), (26, 53.6), (28.2, 62), (29, 70), (26, 72.6), (23.4, 66)]
    private static let foreArm: [P] = [(26, 75.5), (30, 73.4), (32.6, 82), (34.4, 92), (32.6, 94.6), (29.4, 86)]

    private static let front: [(muscle: Muscle, path: Path)] = [
        (.traps, both([(4.6, 30), (6.5, 32.4), (12.4, 35.4), (8, 37), (3, 36.6)])),
        (.shoulders, both(shoulder)),
        (.chest, both([(0.9, 40), (9, 38.6), (16.6, 41.4), (19.2, 47), (17, 54), (10, 57), (3, 55.6), (0.9, 52)])),
        (.biceps, both(upperArm)),
        (.forearms, both(foreArm)),
        (.abs, both([(0.9, 59), (6.6, 59.6), (8, 66), (7.6, 80), (6, 93), (2.4, 103), (0.9, 103)])),
        (.obliques, both([(8.8, 60), (16.6, 57.6), (17, 66), (15.2, 77), (15, 86), (9.4, 92), (9.6, 78)])),
        (.quads, both([(9.4, 100), (16.6, 97), (18.8, 108), (18.2, 121), (16, 134), (12, 141), (8, 139), (5.6, 128), (4.6, 114)])),
        (.calves, both([(9, 149), (13.8, 148), (14.6, 159), (12.6, 172), (9.4, 181), (7, 168), (6.6, 157)]))
    ]

    private static let back: [(muscle: Muscle, path: Path)] = [
        (.traps, both([(0.6, 27), (4, 28.6), (6, 33), (13.4, 36), (10, 42), (6, 52), (0.6, 63)])),
        (.shoulders, both(shoulder)),
        (.lats, both([(8, 52), (12, 45.6), (18.4, 51.6), (18, 62), (15.6, 74), (9.4, 80), (3, 76), (2, 66)])),
        (.triceps, both(upperArm)),
        (.forearms, both(foreArm)),
        (.lowerBack, both([(0.8, 78.6), (4, 79.6), (9.6, 83), (13.4, 88), (8, 92), (0.8, 94)])),
        (.glutes, both([(0.8, 97), (8, 94.4), (15.8, 92.6), (18.8, 101), (17.6, 110), (10, 114), (2, 112)])),
        (.hamstrings, both([(4, 116.4), (11, 117), (18, 113), (17.8, 124), (15.2, 137), (11, 142), (7, 139), (5, 128)])),
        (.calves, both([(6.6, 148), (11, 146), (14.8, 149), (15, 159), (12.6, 171), (9, 175), (6.2, 166), (5.8, 156)]))
    ]

    private static func both(_ half: [P]) -> Path {
        var path = smooth(half.map { CGPoint(x: 50 + $0.0, y: $0.1) })
        path.addPath(smooth(half.map { CGPoint(x: 50 - $0.0, y: $0.1) }))
        return path
    }

    /// Closed Catmull-Rom curve.
    private static func smooth(_ p: [CGPoint]) -> Path {
        var path = Path()
        let n = p.count
        path.move(to: p[0])
        for i in 0..<n {
            let a = p[(i + n - 1) % n], b = p[i], c = p[(i + 1) % n], d = p[(i + 2) % n]
            path.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 7, y: b.y + (c.y - a.y) / 7),
                          control2: CGPoint(x: c.x - (d.x - b.x) / 7, y: c.y - (d.y - b.y) / 7))
        }
        path.closeSubpath()
        return path
    }
}
