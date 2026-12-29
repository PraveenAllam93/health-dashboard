import Observation
import SwiftUI
import UIKit

enum Look: String, CaseIterable, Identifiable {
    case system, light, dark, trippy
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
}

/// The chosen theme.
@Observable
@MainActor
final class LookStore {
    var look: Look = UserDefaults.standard.string(forKey: "look").flatMap(Look.init) ?? .system {
        didSet { UserDefaults.standard.set(look.rawValue, forKey: "look"); apply() }
    }
    var animates: Bool = UserDefaults.standard.object(forKey: "lookAnimates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(animates, forKey: "lookAnimates") }
    }

    /// Set on the window, so open sheets change too.
    func apply() {
        let style: UIUserInterfaceStyle = switch look {
        case .system: .unspecified
        case .light: .light
        case .dark, .trippy: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}

extension EnvironmentValues {
    @Entry var isTrippy = false
    @Entry var lookAnimates = true
}

/// Trippy puts content on glass. The minimal themes leave it on the page, with a line above.
struct Surface: ViewModifier {
    let tint: Color
    var radius: CGFloat = 22
    @Environment(\.isTrippy) private var trippy

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: trippy ? 14 : radius, style: .continuous)
        content
            .background {
                if trippy {
                    shape.fill(PixelArt.glass)
                        .overlay(shape.fill(LinearGradient(colors: [tint.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .center)))
                }
            }
            .overlay {
                if trippy {
                    shape.strokeBorder(LinearGradient(colors: [PixelArt.pink, PixelArt.violet, PixelArt.cyan.opacity(0.8)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                }
            }
            .overlay(alignment: .top) {
                if !trippy { Rectangle().fill(.primary.opacity(0.14)).frame(height: 1) }
            }
    }
}

/// A Form that follows the theme, rows included.
struct LookForm<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.isTrippy) private var trippy

    var body: some View {
        Form {
            Group { content }
                .listRowBackground(trippy ? PixelArt.glass : nil)
                .listRowSeparatorTint(trippy ? PixelArt.pink.opacity(0.25) : nil)
        }
        .themedForm()
    }
}

struct ThemedForm: ViewModifier {
    @Environment(\.isTrippy) private var trippy
    func body(content: Content) -> some View {
        if trippy {
            content.scrollContentBackground(.hidden).background {
                // Forms have small print on the background, so: calmer, and nothing floating past.
                PixelBackground(sprites: false).overlay(Color(red: 0.10, green: 0.02, blue: 0.18).opacity(0.4)).ignoresSafeArea()
            }
        } else { content }
    }
}

extension View {
    func surface(_ tint: Color = .secondary, radius: CGFloat = 22) -> some View { modifier(Surface(tint: tint, radius: radius)) }
    func themedForm() -> some View { modifier(ThemedForm()) }
}

/// A card's symbol: plain in the minimal themes, on a coloured square in Trippy.
struct IconBadge: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 28
    @Environment(\.isTrippy) private var trippy

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * (trippy ? 0.48 : 0.54), weight: trippy ? .bold : .medium))
            .foregroundStyle(tint)
            .frame(width: trippy ? size : nil, height: trippy ? size : nil)
            .background(tint.opacity(trippy ? 0.16 : 0), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct LookPicker: View {
    @Environment(LookStore.self) private var store

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Look.allCases) { look in
                let isOn = store.look == look
                Button { withAnimation(.snappy) { store.look = look } } label: {
                    VStack(spacing: 6) {
                        swatch(look)
                            .frame(height: 74)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), lineWidth: isOn ? 3 : 1))
                        Text(look.name).font(.caption.weight(isOn ? .bold : .regular)).foregroundStyle(Color.primary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: store.look)
    }

    @ViewBuilder private func swatch(_ look: Look) -> some View {
        switch look {
        case .system: HStack(spacing: 0) { sample(.white, .black); sample(.black, .white) }
        case .light: sample(Color(white: 0.96), .black)
        case .dark: sample(Color(white: 0.09), .white)
        case .trippy:
            if let image = PixelArt.frame(time: 3, width: 20, height: 20, sprites: false) {
                Image(decorative: image, scale: 1).interpolation(.none).resizable()
                    .overlay(PixelSprite(art: PixelArt.heart, color: .white).frame(width: 28, height: 24))
            }
        }
    }

    private func sample(_ back: Color, _ front: Color) -> some View {
        ZStack {
            back
            VStack(spacing: 5) {
                Capsule().fill(Theme.move).frame(height: 6)
                Capsule().fill(front.opacity(0.35)).frame(height: 6)
                Capsule().fill(front.opacity(0.2)).frame(height: 6)
            }
            .padding(8)
        }
    }
}
