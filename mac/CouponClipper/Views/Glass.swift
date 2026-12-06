import SwiftUI

/// Liquid glass for the controls, after github.com/bilalgursen/liquid-glass (MIT; a web kit, so only its
/// grammar is followed here, in SwiftUI): glass is for the controls, the card and lists stay plain panels;
/// each control has one motion on a spring. Buttons swell under the pointer and dip when pressed, a notice
/// rises out of the page, sections part, and the clip button keeps its state from "Clip" to "Clipped".
/// On macOS 26 the glass is the system's own; before that it is a material with a rim.
enum LiquidGlass {
    /// A section parting, a screen arriving.
    static let travel = Animation.spring(response: 0.36, dampingFraction: 0.74)
    /// A control answering the pointer or a press.
    static let press = Animation.spring(response: 0.24, dampingFraction: 0.58)
    /// A notice rising.
    static let rise = Animation.spring(response: 0.42, dampingFraction: 0.78)
    /// A list growing by one line while coupons are clipped: quick, no bounce (it happens many times a run).
    static let push = Animation.spring(response: 0.26, dampingFraction: 0.92)

    /// The faint tint clear glass takes over the flat window background, where untinted glass reads as a grey pill.
    static let faint = Color.primary.opacity(0.04)
}

extension View {
    /// Puts the view on glass of this shape. `tint` colours the glass.
    @ViewBuilder
    func glass<S: InsettableShape>(_ shape: S, tint: Color? = LiquidGlass.faint, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(.regularMaterial)
                    shape.fill(tint ?? Color.primary.opacity(0.04))
                    shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.32), Color.primary.opacity(0.08)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
        }
    }

    /// The system's glass button where one fits (macOS 26), the bordered button before.
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
}

/// Press: the label swells a little under the pointer and dips when pressed, on a spring.
struct GlassPressStyle: ButtonStyle {
    var swell: CGFloat = 1.04
    func makeBody(configuration: Configuration) -> some View { PressBody(configuration: configuration, swell: swell) }

    private struct PressBody: View {
        let configuration: Configuration
        let swell: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : (hovering && enabled ? swell : 1))
                .brightness(configuration.isPressed ? 0.05 : 0)
                .opacity(enabled ? 1 : 0.5)
                .animation(LiquidGlass.press, value: configuration.isPressed)
                .animation(LiquidGlass.press, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// A round glass button holding one SF Symbol (refresh), the same height as the row's other controls.
struct GlassIconLabel: View {
    let systemImage: String
    var size: CGFloat = 32
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .contentShape(Circle())
            .glass(Circle(), interactive: true)
    }
}

extension AnyTransition {
    /// Arrive: a notice comes up out of the page under it, a little past its size, and leaves by fading.
    static var glassRise: AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.7, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 18)),
                    removal: .scale(scale: 0.92, anchor: .bottom).combined(with: .opacity))
    }
    /// Part: a section clears from a blur as it opens.
    static var glassPart: AnyTransition {
        .modifier(active: PartEffect(amount: 1), identity: PartEffect(amount: 0))
    }
}

private struct PartEffect: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: amount * 6).opacity(1 - amount).scaleEffect(1 - amount * 0.04, anchor: .top)
    }
}
