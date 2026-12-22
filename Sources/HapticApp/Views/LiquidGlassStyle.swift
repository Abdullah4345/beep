import AppKit
import HapticCore
import SwiftUI

/// Native AppKit `NSVisualEffectView` bridge for macOS 13–25 vibrancy.
struct VisualEffectBlurView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

/// Wraps content in Apple's native `GlassEffectContainer` on macOS 26+.
struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Refined monochrome Apple Liquid Glass surface supporting both macOS 26+ `.glassEffect()`
/// and macOS 13–25 `NSVisualEffectView`, plus VIXI's Higher Contrast transparency mode.
struct LiquidGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let transparency: InterfaceTransparency
    let interactive: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let contrastBacking = transparency == .reduced
            ? (colorScheme == .dark ? Color.black.opacity(0.62) : Color.white.opacity(0.72))
            : Color.clear

        if #available(macOS 26.0, *) {
            content
                .background(shape.fill(contrastBacking))
                .glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: shape
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.22 : 0.45),
                                Color.white.opacity(0.05),
                                Color.white.opacity(colorScheme == .dark ? 0.10 : 0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 24, x: 0, y: 12)
        } else {
            content
                .background(
                    ZStack {
                        VisualEffectBlurView(material: .hudWindow, blendingMode: .behindWindow, state: .active)
                        contrastBacking
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.09 : 0.25),
                                Color.white.opacity(0.015),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .clipShape(shape)
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.45),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0.12)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 22, x: 0, y: 12)
        }
    }
}

/// Subtle recessed monochrome glass well for editors and live transcript panes.
struct LiquidGlassWellModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape.fill(Color.primary.opacity(isFocused ? 0.075 : 0.048))
            )
            .overlay(
                shape.strokeBorder(
                    isFocused ? Color.primary.opacity(0.28) : Color.primary.opacity(0.09),
                    lineWidth: isFocused ? 1.0 : 0.75
                )
                .allowsHitTesting(false)
            )
    }
}

/// Interactive circular/capsule monochrome glass pill surface.
struct LiquidGlassPillModifier: ViewModifier {
    let prominent: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if prominent {
            content
                .background(
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white : Color.black)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                        .allowsHitTesting(false)
                )
        } else if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.09))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
        }
    }
}

// MARK: - Tactile Native Button Styles

@MainActor
private final class HoverTracker: ObservableObject {
    @Published var isHovered = false
}

struct VixiIconButtonStyle: ButtonStyle {
    var diameter: CGFloat = 26
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        VixiIconButtonBody(configuration: configuration, diameter: diameter, reduceMotionOverride: reduceMotion)
    }
}

private struct VixiIconButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let diameter: CGFloat
    let reduceMotionOverride: Bool

    @StateObject private var hover = HoverTracker()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool { systemReduceMotion || reduceMotionOverride }

    var body: some View {
        configuration.label
            .frame(width: diameter, height: diameter)
            .background(
                Circle()
                    .fill(Color.primary.opacity(backgroundOpacity))
            )
            .contentShape(Circle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1.0) : 0.34)
            .scaleEffect(isEnabled && configuration.isPressed && !reduceMotion ? 0.91 : 1.0)
            .animation(reduceMotion ? .easeOut(duration: 0.10) : .spring(response: 0.22, dampingFraction: 0.80), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: hover.isHovered)
            .onHover { hover.isHovered = $0 }
    }

    private var backgroundOpacity: Double {
        guard isEnabled else { return 0 }
        if configuration.isPressed { return 0.16 }
        if hover.isHovered { return 0.10 }
        return 0
    }
}

struct VixiPillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        VixiPillButtonBody(configuration: configuration, prominent: prominent, reduceMotionOverride: reduceMotion)
    }
}

private struct VixiPillButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    let reduceMotionOverride: Bool

    @StateObject private var hover = HoverTracker()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool { systemReduceMotion || reduceMotionOverride }

    var body: some View {
        configuration.label
            .liquidGlassPill(prominent: prominent)
            .overlay(
                Capsule()
                    .fill(Color.primary.opacity(hoverOverlayOpacity))
                    .allowsHitTesting(false)
            )
            .contentShape(Capsule())
            .opacity(isEnabled ? 1.0 : 0.36)
            .scaleEffect(isEnabled && configuration.isPressed && !reduceMotion ? 0.94 : 1.0)
            .animation(reduceMotion ? .easeOut(duration: 0.10) : .spring(response: 0.22, dampingFraction: 0.80), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: hover.isHovered)
            .onHover { hover.isHovered = $0 }
    }

    private var hoverOverlayOpacity: Double {
        guard isEnabled else { return 0 }
        if configuration.isPressed { return 0.10 }
        if hover.isHovered { return 0.05 }
        return 0
    }
}

/// Signature Fox-inspired warm burnt orange Liquid Glass accent for VIXI's primary Play controls.
struct VixiOrangeGlassButtonStyle: ButtonStyle {
    var isPlaying: Bool = false
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        VixiOrangeGlassButtonBody(
            configuration: configuration,
            isPlaying: isPlaying,
            reduceMotionOverride: reduceMotion
        )
    }
}

private struct VixiOrangeGlassButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isPlaying: Bool
    let reduceMotionOverride: Bool

    @StateObject private var hover = HoverTracker()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool { systemReduceMotion || reduceMotionOverride }

    // Sophisticated fox-inspired burnt orange (matches VIXI's supplied Fox logo without looking neon)
    private let vixiOrange = Color(red: 0.89, green: 0.34, blue: 0.15)

    var body: some View {
        orangeGlassBase
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(hover.isHovered ? 0.48 : 0.34),
                                Color.white.opacity(0.08),
                                vixiOrange.opacity(0.35)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            )
            .shadow(
                color: vixiOrange.opacity(isEnabled ? (hover.isHovered || isPlaying ? 0.42 : 0.26) : 0.0),
                radius: hover.isHovered || isPlaying ? 12 : 8,
                x: 0,
                y: 4
            )
            .contentShape(Capsule())
            .opacity(isEnabled ? 1.0 : 0.38)
            .scaleEffect(isEnabled && configuration.isPressed && !reduceMotion ? 0.94 : 1.0)
            .animation(reduceMotion ? .easeOut(duration: 0.10) : .spring(response: 0.22, dampingFraction: 0.80), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.16), value: hover.isHovered)
            .animation(.easeInOut(duration: 0.20), value: isPlaying)
            .onHover { hover.isHovered = $0 }
    }

    @ViewBuilder
    private var orangeGlassBase: some View {
        if #available(macOS 26.0, *) {
            configuration.label
                .background(
                    Capsule()
                        .fill(vixiOrange.opacity(hover.isHovered ? 0.78 : 0.68))
                )
                .glassEffect(.regular.tint(vixiOrange.opacity(0.75)).interactive(), in: Capsule())
        } else {
            configuration.label
                .background(
                    ZStack {
                        Capsule()
                            .fill(vixiOrange.opacity(hover.isHovered ? 0.84 : 0.74))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.28),
                                        Color.white.opacity(0.04),
                                        Color.clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }
                )
        }
    }
}

extension View {
    func liquidGlassSurface(
        cornerRadius: CGFloat = 24,
        transparency: InterfaceTransparency = .standard,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(cornerRadius: cornerRadius, transparency: transparency, interactive: interactive))
    }

    func liquidGlassWell(cornerRadius: CGFloat = 14, isFocused: Bool = false) -> some View {
        modifier(LiquidGlassWellModifier(cornerRadius: cornerRadius, isFocused: isFocused))
    }

    func liquidGlassPill(prominent: Bool = false) -> some View {
        modifier(LiquidGlassPillModifier(prominent: prominent))
    }
}
