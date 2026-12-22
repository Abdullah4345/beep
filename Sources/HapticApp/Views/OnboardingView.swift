import HapticCore
import SwiftUI

/// First-run onboarding guide for VIXI featuring the supplied Fox logo and trackpad acoustics tips.
struct OnboardingView: View {
    @ObservedObject var playbackManager: PlaybackManager
    @ObservedObject var settings: SettingsManager
    let onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                VixiLogoView(height: 54)

                Text("Welcome to VIXI")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))

                Text("Your MacBook's trackpad can speak — no speakers required.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 14)

            VStack(alignment: .leading, spacing: 12) {
                tipRow(
                    icon: "speaker.slash",
                    title: "Sound comes from the trackpad",
                    detail: "VIXI vibrates the Force Touch motor under the glass. Mute your speakers to hear it for yourself."
                )
                tipRow(
                    icon: "table.furniture",
                    title: "Place your MacBook on a hard surface",
                    detail: "A desk or table amplifies trackpad vibrations. On your lap it will sound quieter."
                )
                tipRow(
                    icon: "hand.raised",
                    title: "Keep hands off the trackpad while speaking",
                    detail: "Touching the glass dampens the vibration and reduces clarity."
                )
                tipRow(
                    icon: "laptopcomputer",
                    title: "Hardware status",
                    detail: playbackManager.hardwareReport.isSupported
                        ? "Ready: \(playbackManager.hardwareReport.statusSummary)."
                        : playbackManager.hardwareReport.statusSummary
                )
            }
            .padding(14)
            .liquidGlassWell(cornerRadius: 14)

            HStack(spacing: 10) {
                if playbackManager.hardwareReport.isSupported {
                    Button("Test Trackpad") {
                        playbackManager.playDiagnosticChime()
                    }
                    .controlSize(.regular)
                }
                Spacer()
                Button {
                    onContinue()
                } label: {
                    Text("Get Started")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(colorScheme == .dark ? .black : .white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                }
                .buttonStyle(VixiPillButtonStyle(prominent: true, reduceMotion: settings.reduceMotionOverride))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460, height: 460)
        .background(VisualEffectBlurView(material: .windowBackground, blendingMode: .behindWindow, state: .active))
    }

    private func tipRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.82))
                .frame(width: 22, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
