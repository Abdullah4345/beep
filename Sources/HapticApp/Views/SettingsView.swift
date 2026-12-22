import HapticCore
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case speech
    case haptics
    case safety
    case appearance
    case accessibility
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .speech: return "Speech"
        case .haptics: return "Haptics"
        case .safety: return "Hardware Safety"
        case .appearance: return "Appearance"
        case .accessibility: return "Accessibility"
        case .about: return "About VIXI"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .speech: return "waveform"
        case .haptics: return "hand.tap"
        case .safety: return "shield.lefthalf.filled"
        case .appearance: return "circle.lefthalf.filled"
        case .accessibility: return "accessibility"
        case .about: return "info.circle"
        }
    }
}

@MainActor
final class SettingsViewState: ObservableObject {
    @Published var selectedSection: SettingsSection = .general
    @Published var updateStatusMessage: String?
    @Published var showTechnicalDiagnostics: Bool = false
}

/// Modern macOS Settings experience for VIXI with a translucent sidebar and clean detail pane.
struct SettingsView: View {
    @ObservedObject var settings: SettingsManager
    @ObservedObject var playbackManager: PlaybackManager
    @ObservedObject var safetyObserver: SafetyStateObserver
    @ObservedObject var viewState: SettingsViewState
    let onReplayOnboarding: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var reduceMotion: Bool {
        systemReduceMotion || settings.reduceMotionOverride
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().opacity(0.3)
            detailPane
        }
        .frame(width: 680, height: 500)
        .background(VisualEffectBlurView(material: .windowBackground, blendingMode: .behindWindow, state: .active))
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                VixiLogoView(height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text("VIXI")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .tracking(1.2)
                    Text("Settings")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 26)

            VStack(spacing: 3) {
                ForEach(SettingsSection.allCases) { section in
                    sidebarRow(for: section)
                }
            }
            .padding(.horizontal, 8)

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(playbackManager.hardwareReport.isSupported ? Color.primary : Color.secondary.opacity(0.5))
                    .frame(width: 6, height: 6)
                Text(playbackManager.hardwareReport.isSupported ? "Trackpad Ready" : "Hardware Check")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(width: 196)
        .background(VisualEffectBlurView(material: .sidebar, blendingMode: .behindWindow, state: .active))
    }

    private func sidebarRow(for section: SettingsSection) -> some View {
        let isSelected = viewState.selectedSection == section
        return Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.10) : .easeInOut(duration: 0.16)) {
                viewState.selectedSection = section
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: section.symbol)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .frame(width: 18)
                Text(section.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                Spacer()
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.11) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail Pane

    private var detailPane: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 20) {
                sectionHeader(viewState.selectedSection.title)

                Group {
                    switch viewState.selectedSection {
                    case .general: generalSection
                    case .speech: speechSection
                    case .haptics: hapticsSection
                    case .safety: hardwareSafetySection
                    case .appearance: appearanceSection
                    case .accessibility: accessibilitySection
                    case .about: aboutSection
                    }
                }
                .id(viewState.selectedSection)
                .transition(.opacity)
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.10) : .easeInOut(duration: 0.16), value: viewState.selectedSection)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 19, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
    }

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.6)

            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .liquidGlassWell(cornerRadius: 12)
        }
    }

    private func rowDivider() -> some View {
        Divider().opacity(0.22).padding(.vertical, 6)
    }

    // MARK: - General

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Startup & Menu Bar") {
                Toggle("Launch VIXI at login", isOn: $settings.launchAtLogin)
                    .padding(.vertical, 6)
                rowDivider()
                Toggle("Show VIXI logo in menu bar", isOn: $settings.showMenuBarIcon)
                    .padding(.vertical, 6)
            }

            settingsGroup("Floating Interface") {
                HStack {
                    Text("Default opening state")
                    Spacer()
                    Picker("Default opening state", selection: $settings.defaultInterfaceState) {
                        ForEach(DefaultInterfaceState.allCases) { state in
                            Text(state.displayName).tag(state)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                .padding(.vertical, 6)

                rowDivider()

                HStack {
                    Text("Appearance")
                    Spacer()
                    Picker("Appearance", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
                .padding(.vertical, 6)
            }

            settingsGroup("Onboarding & Reset") {
                HStack {
                    Text("Welcome guide")
                    Spacer()
                    Button("Show Guide") { onReplayOnboarding() }
                        .controlSize(.small)
                }
                .padding(.vertical, 6)
                rowDivider()
                HStack {
                    Text("Restore default settings")
                    Spacer()
                    Button("Reset All", role: .destructive) { settings.resetToDefaults() }
                        .controlSize(.small)
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Speech

    private var speechSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("System Voice") {
                HStack(spacing: 10) {
                    Text("Default voice")
                    Spacer()
                    Picker("Default voice", selection: Binding(
                        get: { settings.selectedVoiceIdentifier ?? playbackManager.availableVoices.first?.id ?? "" },
                        set: { settings.selectedVoiceIdentifier = $0 }
                    )) {
                        ForEach(playbackManager.availableVoices) { voice in
                            Text(voice.displayLabel).tag(voice.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 230)
                }
                .padding(.vertical, 6)

                rowDivider()

                HStack {
                    Text("Trackpad voice preview")
                    Spacer()
                    Button("Refresh Voices") {
                        playbackManager.refreshVoices()
                    }
                    .controlSize(.small)

                    Button(playbackManager.isPreviewingVoice ? "Previewing…" : "Preview on Trackpad") {
                        if let id = settings.selectedVoiceIdentifier ?? playbackManager.availableVoices.first?.id {
                            playbackManager.previewVoice(id: id)
                        }
                    }
                    .controlSize(.small)
                    .disabled(playbackManager.availableVoices.isEmpty)
                }
                .padding(.vertical, 6)
            }

            settingsGroup("Timing") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Speech speed")
                        Spacer()
                        Text(String(format: "%.2f×", settings.playbackSpeed))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.playbackSpeed, in: 0.5...1.8, step: 0.05)
                        .tint(.primary)
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Haptics

    private var hapticsSection: some View {
        let report = playbackManager.hardwareReport
        return VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Actuator Output") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Haptic intensity")
                        Spacer()
                        Text("\(Int((settings.hapticIntensity * 100).rounded()))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.hapticIntensity, in: 0.2...1.0, step: 0.05)
                        .tint(.primary)
                    Text("Strictly capped at 100% of the Force Touch actuator's normal rated maximum.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)

                rowDivider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Processing profile")
                        Text(settings.processingProfile.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Processing profile", selection: $settings.processingProfile) {
                        ForEach(SpeechProcessingProfile.allCases) { profile in
                            Text(profile.displayName).tag(profile)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 175)
                }
                .padding(.vertical, 6)

                rowDivider()

                Toggle("Prefer external Magic Trackpad", isOn: $settings.preferExternalTrackpad)
                    .padding(.vertical, 6)
            }

            settingsGroup("Hardware Diagnostics") {
                diagnosticRow("Status", value: report.statusSummary)
                rowDivider()
                diagnosticRow("Mac Model", value: "\(report.macModel) (\(report.architecture))")
                rowDivider()
                diagnosticRow("macOS", value: report.macOSVersionString)
                rowDivider()
                diagnosticRow("MultitouchSupport", value: report.isFrameworkLoaded ? "Loaded" : "Unavailable")
                rowDivider()
                diagnosticRow("Speakers Muted", value: speakersMutedLabel)
                rowDivider()

                HStack {
                    Button("Refresh Diagnostics") {
                        playbackManager.refreshDiagnostics()
                    }
                    .controlSize(.small)
                    Spacer()
                    Button("Play Trackpad Test Chime") {
                        playbackManager.playDiagnosticChime()
                    }
                    .controlSize(.small)
                    .disabled(!report.isSupported)
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func diagnosticRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, design: .monospaced))
        }
        .padding(.vertical, 4)
    }

    private var speakersMutedLabel: String {
        switch playbackManager.speakersMuted {
        case .some(true): return "Yes"
        case .some(false): return "No"
        case .none: return "Unknown"
        }
    }

    // MARK: - Hardware Safety

    private var hardwareSafetySection: some View {
        let report = playbackManager.hardwareReport
        let usage = safetyObserver.usage
        return VStack(alignment: .leading, spacing: 18) {
            // A. Hardware Status
            settingsGroup("Hardware Status") {
                diagnosticRow("Trackpad Detection", value: report.devices.first?.displayName ?? "None Detected")
                rowDivider()
                diagnosticRow("Initialization", value: report.isFrameworkLoaded ? (safetyObserver.engine.hardwareLockReason == nil ? "Initialized" : "Locked") : "Unavailable")
                rowDivider()
                HStack {
                    Text("Safety Engine")
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(safetyObserver.status.isBlocked ? Color.orange : Color.primary)
                            .frame(width: 6, height: 6)
                        Text(safetyObserver.status.summaryLabel)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }
                .padding(.vertical, 4)
                rowDivider()
                diagnosticRow("Compatibility", value: report.statusSummary)
            }

            // B. Playback Protection
            settingsGroup("Playback Protection") {
                Toggle("Enable hardware protection", isOn: $safetyObserver.configuration.isProtectionEnabled)
                    .padding(.vertical, 6)

                rowDivider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Max continuous playback")
                        Spacer()
                        Text("\(Int(safetyObserver.configuration.maxContinuousPlaybackSeconds))s")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $safetyObserver.configuration.maxContinuousPlaybackSeconds,
                        in: SafetyConfiguration.minContinuousSeconds...SafetyConfiguration.maxContinuousSeconds,
                        step: 5
                    )
                    .tint(.primary)
                    .disabled(!safetyObserver.configuration.isProtectionEnabled)
                }
                .padding(.vertical, 6)

                rowDivider()

                Toggle("Automatic cooldown", isOn: $safetyObserver.configuration.automaticCooldownEnabled)
                    .disabled(!safetyObserver.configuration.isProtectionEnabled)
                    .padding(.vertical, 6)

                rowDivider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Cooldown duration")
                        Spacer()
                        Text("\(Int(safetyObserver.configuration.cooldownDurationSeconds))s")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $safetyObserver.configuration.cooldownDurationSeconds,
                        in: SafetyConfiguration.minCooldownSeconds...SafetyConfiguration.maxCooldownSeconds,
                        step: 1
                    )
                    .tint(.primary)
                    .disabled(!safetyObserver.configuration.isProtectionEnabled || !safetyObserver.configuration.automaticCooldownEnabled)
                }
                .padding(.vertical, 6)

                rowDivider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Maximum motor intensity")
                        Spacer()
                        Text("\(Int((safetyObserver.configuration.maxMotorIntensity * 100).rounded()))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $safetyObserver.configuration.maxMotorIntensity,
                        in: SafetyConfiguration.minConfigurableIntensity...SafetyConfiguration.absoluteMaxIntensity,
                        step: 0.05
                    )
                    .tint(.primary)
                    Text("Precautionary limits enforced across Speech, Tones, and Music. Motor strength never exceeds the trackpad's normal rated maximum (100%).")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            // C. Usage Statistics
            settingsGroup("Usage Statistics") {
                diagnosticRow("Total active playback", value: formatDuration(usage.totalPlaybackSeconds))
                rowDivider()
                diagnosticRow("Current session", value: formatDuration(usage.currentSessionSeconds))
                rowDivider()
                diagnosticRow("Total sessions", value: "\(usage.totalSessions)")
                rowDivider()
                diagnosticRow("Speech · Tones · Music", value: "\(formatDuration(usage.speechSeconds)) · \(formatDuration(usage.toneSeconds)) · \(formatDuration(usage.musicSeconds))")
                rowDivider()
                diagnosticRow("Cooldown events", value: "\(usage.cooldownEvents)")
                rowDivider()
                HStack {
                    Text("Stored locally only (no text recorded)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button("Reset Statistics", role: .destructive) {
                        safetyObserver.resetUsageStatistics()
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 6)
            }

            // D. Diagnostics
            settingsGroup("Diagnostics") {
                HStack(spacing: 10) {
                    Button("Run Hardware Diagnostics") {
                        playbackManager.refreshDiagnostics()
                        safetyObserver.refresh()
                    }
                    .controlSize(.small)

                    Button("Reinitialize Trackpad") {
                        safetyObserver.revalidateHardware(preferExternal: settings.preferExternalTrackpad)
                        playbackManager.refreshDiagnostics()
                    }
                    .controlSize(.small)

                    Spacer()
                }
                .padding(.vertical, 6)

                rowDivider()

                DisclosureGroup("Technical Diagnostics & History", isExpanded: $viewState.showTechnicalDiagnostics) {
                    VStack(alignment: .leading, spacing: 8) {
                        if safetyObserver.recentHardwareErrors.isEmpty && safetyObserver.recentEvents.isEmpty {
                            Text("No safety events or hardware errors recorded.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                        } else {
                            if !safetyObserver.recentHardwareErrors.isEmpty {
                                Text("Recent Hardware Errors (\(safetyObserver.recentHardwareErrors.count))")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(safetyObserver.recentHardwareErrors.prefix(5)) { err in
                                    Text("• \(err.message)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            if !safetyObserver.recentEvents.isEmpty {
                                Text("Safety Event History (\(safetyObserver.recentEvents.count))")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                                ForEach(safetyObserver.recentEvents.prefix(8)) { ev in
                                    Text("• \(ev.message)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            HStack {
                                Spacer()
                                Button("Clear History") {
                                    safetyObserver.clearHistory()
                                }
                                .controlSize(.mini)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.vertical, 4)
            }
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)s" }
        let mins = total / 60
        let secs = total % 60
        return "\(mins)m \(secs)s"
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Theme") {
                HStack {
                    Text("Appearance")
                    Spacer()
                    Picker("Appearance", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
                .padding(.vertical, 6)
            }

            settingsGroup("Glass & Motion") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Surface translucency")
                        Text("Higher Contrast adds a denser monochrome backing for busy wallpapers.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Surface translucency", selection: $settings.interfaceTransparency) {
                        ForEach(InterfaceTransparency.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
                .padding(.vertical, 6)

                rowDivider()

                Toggle("Prefer simplified transitions", isOn: $settings.reduceMotionOverride)
                    .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Accessibility

    private var accessibilitySection: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Motion") {
                Toggle("Reduce motion in VIXI", isOn: $settings.reduceMotionOverride)
                    .padding(.vertical, 6)
                rowDivider()
                HStack {
                    Text("macOS Reduce Motion")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(systemReduceMotion ? "Enabled" : "Off")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 5)
            }

            settingsGroup("Readability") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Interface text scale")
                        Text("Adjusts text sizing inside the floating VIXI workspace.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Interface text scale", selection: $settings.interfaceScale) {
                        ForEach(InterfaceScale.allCases) { scale in
                            Text(scale.displayName).tag(scale)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - About VIXI

    private var aboutSection: some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                VixiLogoView(height: 62)

                Text("VIXI")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .tracking(2.0)

                Text("Trackpad Haptic Speech for macOS")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)

                Text("Version \(appVersionString)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

            settingsGroup("Information") {
                diagnosticRow("Bundle Identifier", value: Bundle.main.bundleIdentifier ?? "com.haptic.trackpadspeech")
                rowDivider()
                diagnosticRow("Architecture", value: playbackManager.hardwareReport.architecture)
                rowDivider()
                HStack {
                    Text("Inspired by")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let url = URL(string: "https://github.com/os6/nospeaker") {
                        Link("NO SPEAKER (os6/nospeaker)", destination: url)
                            .font(.system(size: 12))
                    }
                }
                .padding(.vertical, 5)
            }

            HStack(spacing: 10) {
                Button("Check for Updates") {
                    viewState.updateStatusMessage = "VIXI \(appVersionString) is installed. Distribute public builds via signed releases."
                }
                .controlSize(.small)
                Spacer()
            }

            if let msg = viewState.updateStatusMessage {
                Text(msg)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("Uses Apple's private MultitouchSupport framework. Motor strength is strictly limited to normal maximum.")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var appVersionString: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
