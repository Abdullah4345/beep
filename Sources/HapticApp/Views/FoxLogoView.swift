import AppKit
import SwiftUI

/// Renders VIXI's fox emoji 🦊 identity cleanly at any size with optional live haptic pulse.
struct VixiLogoView: View {
    var height: CGFloat = 20
    var pulsingLevel: Float = 0
    var isActive: Bool = false
    var reduceMotion: Bool = false

    var body: some View {
        Text("🦊")
            .font(.system(size: height))
            .frame(height: height)
            .scaleEffect(isActive && !reduceMotion ? (1.0 + CGFloat(pulsingLevel) * 0.10) : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pulsingLevel)
            .accessibilityLabel("VIXI")
    }
}
