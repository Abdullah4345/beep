import HapticCore
import SwiftUI

/// Monochrome animated haptic waveform driven directly by real-time trackpad motor telemetry.
struct HapticActivityIndicator: View {
    let telemetry: HapticTelemetry
    let isActive: Bool
    var barCount: Int = 7
    var maxHeight: CGFloat = 16

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<barCount, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(barColor)
                    .frame(width: 2.5, height: barHeight(for: index))
                    .animation(.easeOut(duration: 0.08), value: telemetry.level)
                    .animation(.easeOut(duration: 0.08), value: telemetry.formant1Hz)
            }
        }
        .frame(height: maxHeight)
        .accessibilityLabel(isActive ? "Trackpad haptic motor active" : "Trackpad haptic motor idle")
    }

    private func barHeight(for index: Int) -> CGFloat {
        guard isActive else { return 3.5 }
        let level = CGFloat(min(1.0, max(0.0, telemetry.level)))
        if level <= 0.01 { return 4.0 }

        let center = CGFloat(barCount - 1) / 2.0
        let distance = abs(CGFloat(index) - center) / max(1.0, center)
        let envelope = 1.0 - 0.55 * distance
        let phase = (telemetry.segmentTime * 18.0) + Double(index) * 0.9
        let freqMod = telemetry.isVoiced
            ? (0.72 + 0.28 * sin(phase + telemetry.formant1Hz * 0.004))
            : (0.65 + 0.35 * sin(phase * 2.1))
        let h = 4.0 + (maxHeight - 4.0) * level * envelope * CGFloat(freqMod)
        return max(3.5, min(maxHeight, h))
    }

    private var barColor: Color {
        guard isActive else { return Color.primary.opacity(0.22) }
        return telemetry.isVoiced ? Color.primary.opacity(0.92) : Color.primary.opacity(0.55)
    }
}
