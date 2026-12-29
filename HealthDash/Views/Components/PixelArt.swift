import SwiftUI

/// Draws the Trippy theme: a tiny dithered picture, scaled up without smoothing so every pixel shows.
enum PixelArt {
    static let pink = Color(red: 1.00, green: 0.36, blue: 0.74)
    static let violet = Color(red: 0.60, green: 0.32, blue: 1.00)
    static let cyan = Color(red: 0.42, green: 0.93, blue: 1.00)

    /// Plum glass for cards and rows. Dark enough for white text, never black.
    static let glass = LinearGradient(colors: [Color(red: 0.32, green: 0.11, blue: 0.45).opacity(0.86),
                                               Color(red: 0.21, green: 0.08, blue: 0.40).opacity(0.86)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)

    static let heart = [".##.##.", "#######", "#######", "#######", ".#####.", "..###..", "...#..."]
    static let star = ["...#...", "...#...", "..###..", "#######", "..###..", "...#...", "...#..."]
    static let dumbbell = ["##.....##", "##.....##", "#########", "##.....##", "##.....##"]
    static let bolt = ["...##", "..##.", ".####", "..##.", ".##..", "#...."]

    private static let palette: [(UInt8, UInt8, UInt8)] = [
        (14, 4, 28), (24, 7, 46), (40, 11, 72), (64, 17, 102), (98, 25, 134), (146, 34, 156), (204, 52, 170), (250, 98, 192)
    ]
    private static let bayer: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { ($0 + 0.5) / 16 - 0.5 }
    private static let floating = [heart, star, dumbbell, bolt, heart, star, dumbbell]

    static func frame(time t: Double, width: Int, height: Int, sprites: Bool = true) -> CGImage? {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let w = Double(width), h = Double(height)
        let waveX = (0..<width).map { sin(Double($0) * 0.16 + t * 0.55) }
        let waveY = (0..<height).map { sin(Double($0) * 0.11 - t * 0.4) }
        let cx = w / 2 + sin(t * 0.23) * w * 0.4, cy = h * 0.3 + cos(t * 0.19) * h * 0.2

        pixels.withUnsafeMutableBufferPointer { out in
            for y in 0..<height {
                // Brightest at the top, calmer lower down where most of the reading happens.
                let light = 0.95 - 0.35 * Double(y) / h
                let dy = Double(y) - cy
                for x in 0..<width {
                    let dx = Double(x) - cx
                    let ripple = sin((dx * dx + dy * dy).squareRoot() * 0.24 - t * 0.9)
                    let twist = sin(Double(x + y) * 0.09 + waveY[y] * 1.6 + t * 0.35)
                    let value = ((waveX[x] + waveY[y] + ripple + twist) / 8 + 0.5) * light
                    let shade = min(7, max(0, Int(value * 8.6 + bayer[(y & 3) * 4 + (x & 3)])))
                    let c = palette[shade], i = (y * width + x) * 4
                    out[i] = c.0; out[i + 1] = c.1; out[i + 2] = c.2
                }
            }
            guard sprites else { return }
            for (n, art) in floating.enumerated() {
                let k = Double(n)
                let lane = (k * 0.618).truncatingRemainder(dividingBy: 1)
                let travel = h + 20
                let top = Int(h + 8 - (t * (1.6 + lane * 1.8) + k * travel / 7).truncatingRemainder(dividingBy: travel))
                let left = Int(lane * (w - 8) + sin(t * 0.5 + k * 2) * 3)
                let color: (UInt8, UInt8, UInt8) = n % 3 == 1 ? (112, 236, 255) : n % 3 == 2 ? (178, 120, 255) : (255, 140, 210)
                for (row, line) in art.enumerated() {
                    for (column, mark) in line.utf8.enumerated() where mark == 35 {
                        let x = left + column, y = top + row
                        guard x >= 0, x < width, y >= 0, y < height else { continue }
                        let i = (y * width + x) * 4
                        out[i] = color.0; out[i + 1] = color.1; out[i + 2] = color.2
                    }
                }
            }
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// Stands still with Reduce Motion, in Low Power Mode, when turned off in Settings, and on tabs you aren't looking at.
struct PixelBackground: View {
    var sprites = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lookAnimates) private var animates
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var visible = false

    var body: some View {
        GeometryReader { geo in
            let width = 56
            let height = max(1, min(200, Int(geo.size.height / max(1, geo.size.width) * CGFloat(width))))
            TimelineView(.animation(minimumInterval: 1 / 12, paused: !visible || !animates || reduceMotion || lowPower)) { context in
                let time = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                if let image = PixelArt.frame(time: time, width: width, height: height, sprites: sprites) {
                    Image(decorative: image, scale: 1).interpolation(.none).resizable()
                }
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityHidden(true)
    }
}

struct PixelSprite: View {
    let art: [String]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let columns = art.map(\.count).max() ?? 1
            let unit = min(size.width / CGFloat(columns), size.height / CGFloat(art.count))
            let x0 = (size.width - unit * CGFloat(columns)) / 2, y0 = (size.height - unit * CGFloat(art.count)) / 2
            for (y, line) in art.enumerated() {
                for (x, mark) in line.enumerated() where mark == "#" {
                    context.fill(Path(CGRect(x: x0 + CGFloat(x) * unit, y: y0 + CGFloat(y) * unit, width: unit + 0.4, height: unit + 0.4)), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
