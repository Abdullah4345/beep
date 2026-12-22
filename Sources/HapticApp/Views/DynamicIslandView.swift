import HapticCore
import SwiftUI

/// Unified Dynamic Island-inspired Liquid Glass interface for VIXI:
/// Speech, Tones, and Music with a borderless text editor and Orange Liquid Glass Play button.
struct DynamicIslandView: View {
    @ObservedObject var viewModel: IslandViewModel
    @ObservedObject var playbackManager: PlaybackManager
    @ObservedObject var toneManager: TonePlaybackManager
    @ObservedObject var musicManager: MusicPlaybackManager
    @ObservedObject var settings: SettingsManager

    let onToggleExpand: () -> Void
    let onClose: () -> Void
    let onOpenSettings: () -> Void
    let onShowOnboarding: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @FocusState private var isCompactFieldFocused: Bool
    @FocusState private var isExpandedEditorFocused: Bool

    private var reduceMotion: Bool {
        systemReduceMotion || settings.reduceMotionOverride
    }

    private var isExpanded: Bool {
        viewModel.mode == .expanded
    }

    private var scale: CGFloat {
        CGFloat(settings.interfaceScale.fontMultiplier)
    }

    private var morphAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.16)
            : .spring(response: 0.36, dampingFraction: 0.88)
    }

    private var subtleAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.20)
    }

    private var containerWidth: CGFloat {
        isExpanded ? 528 : 448
    }

    private var containerCornerRadius: CGFloat {
        isExpanded ? 24 : 22
    }

    private var shouldShowTranscript: Bool {
        !playbackManager.spokenText.isEmpty && (playbackManager.state.isActive || playbackManager.progress > 0)
    }

    private var activePulseLevel: Float {
        if playbackManager.state == .playing { return playbackManager.telemetry.level }
        if toneManager.isPlaying { return toneManager.activeLevel }
        if musicManager.isPlaying { return musicManager.activeLevel }
        return 0
    }

    private var isAnythingPlaying: Bool {
        playbackManager.state == .playing || toneManager.isPlaying || musicManager.isPlaying
    }

    var body: some View {
        VStack(spacing: 0) {
            LiquidGlassContainer(spacing: 10) {
                VStack(spacing: isExpanded ? 13 : 0) {
                    topBar

                    if isExpanded {
                        expandedWorkspace
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .opacity.combined(with: .offset(y: -6))
                            )
                    }
                }
                .padding(.horizontal, isExpanded ? 18 : 14)
                .padding(.vertical, isExpanded ? 16 : 9)
                .frame(width: containerWidth, alignment: .top)
                .liquidGlassSurface(
                    cornerRadius: containerCornerRadius,
                    transparency: settings.interfaceTransparency
                )
                .clipped()
            }
            .padding(.top, 4)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(morphAnimation, value: isExpanded)
        .animation(subtleAnimation, value: viewModel.workspace)
        .animation(subtleAnimation, value: playbackManager.state)
        .animation(subtleAnimation, value: shouldShowTranscript)
        .onChange(of: viewModel.focusToken) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                if viewModel.mode == .compact {
                    isExpandedEditorFocused = false
                    isCompactFieldFocused = true
                } else if viewModel.mode == .expanded && viewModel.workspace == .speech {
                    isCompactFieldFocused = false
                    isExpandedEditorFocused = true
                }
            }
        }
    }

    // MARK: - Anchored Top Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                VixiLogoView(
                    height: isExpanded ? 21 : 19,
                    pulsingLevel: activePulseLevel,
                    isActive: isAnythingPlaying,
                    reduceMotion: reduceMotion
                )

                Text("VIXI")
                    .font(.system(size: (isExpanded ? 13.5 : 12.5) * scale, weight: .semibold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(.primary)
                    .fixedSize()
            }

            if isExpanded {
                if playbackManager.speakersMuted == true {
                    Label("Muted", systemImage: "speaker.slash.fill")
                        .font(.system(size: 10 * scale, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .transition(.opacity)
                }

                Spacer(minLength: 4)

                HapticActivityIndicator(
                    telemetry: effectiveTelemetry,
                    isActive: isAnythingPlaying,
                    barCount: 7,
                    maxHeight: 14
                )

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(VixiIconButtonStyle(diameter: 26, reduceMotion: reduceMotion))
                .help("VIXI Settings (⌘,)")

                Button(action: onToggleExpand) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(VixiIconButtonStyle(diameter: 26, reduceMotion: reduceMotion))
                .help("Collapse to compact pill")

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(VixiIconButtonStyle(diameter: 26, reduceMotion: reduceMotion))
                .help("Hide to menu bar")
            } else {
                compactMiddleContent

                // Orange Liquid Glass Play / Pause button
                Button {
                    playbackManager.togglePlayPause(text: viewModel.inputText)
                } label: {
                    Group {
                        if playbackManager.state == .preparing {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.62)
                                .tint(.white)
                        } else {
                            Image(systemName: compactPlayPauseSymbol)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 28, height: 28)
                }
                .buttonStyle(VixiOrangeGlassButtonStyle(isPlaying: playbackManager.state == .playing, reduceMotion: reduceMotion))
                .disabled(!playbackManager.state.isActive && viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(compactPlayPauseTooltip)

                if playbackManager.state.isActive {
                    Button {
                        playbackManager.stop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(VixiPillButtonStyle(prominent: false, reduceMotion: reduceMotion))
                    .help("Stop speaking")
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85)))
                }

                Button(action: onToggleExpand) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(VixiIconButtonStyle(diameter: 26, reduceMotion: reduceMotion))
                .help("Expand VIXI")
            }
        }
        .frame(minHeight: 34)
    }

    @ViewBuilder
    private var compactMiddleContent: some View {
        if playbackManager.state.isActive {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(activeCompactPreview)
                        .font(.system(size: 12.5 * scale, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(.primary)

                    ProgressView(value: playbackManager.progress)
                        .progressViewStyle(.linear)
                        .controlSize(.mini)
                        .tint(.primary)
                        .animation(.linear(duration: 0.08), value: playbackManager.progress)
                }
                HapticActivityIndicator(
                    telemetry: playbackManager.telemetry,
                    isActive: playbackManager.state == .playing,
                    barCount: 4,
                    maxHeight: 13
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onToggleExpand() }
            .transition(.opacity)
        } else {
            // Borderless compact text field integrated directly into the Liquid Glass pill
            VStack(spacing: 2) {
                TextField("Type to speak through trackpad…", text: $viewModel.inputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13 * scale))
                    .focused($isCompactFieldFocused)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                    .onSubmit {
                        if !viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            playbackManager.play(text: viewModel.inputText)
                        }
                    }

                Rectangle()
                    .fill(Color.primary.opacity(isCompactFieldFocused ? 0.28 : 0.0))
                    .frame(height: 1)
                    .animation(.easeOut(duration: 0.16), value: isCompactFieldFocused)
            }
            .transition(.opacity)
        }
    }

    // MARK: - Expanded Workspace (Speech | Tones | Music)

    private var expandedWorkspace: some View {
        VStack(spacing: 13) {
            modeSwitcher

            if !playbackManager.hardwareReport.isSupported {
                unsupportedHardwareBanner
            }

            Group {
                switch viewModel.workspace {
                case .speech:
                    speechWorkspace
                case .tones:
                    TonesWorkspaceView(
                        toneManager: toneManager,
                        scale: scale,
                        reduceMotion: reduceMotion
                    )
                case .music:
                    MusicWorkspaceView(
                        musicManager: musicManager,
                        sequence: musicManager.sequence,
                        scale: scale,
                        reduceMotion: reduceMotion
                    )
                }
            }
            .id(viewModel.workspace)
            .transition(.opacity)
        }
    }

    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(VixiWorkspaceMode.allCases) { mode in
                let selected = viewModel.workspace == mode
                Button {
                    withAnimation(subtleAnimation) {
                        viewModel.workspace = mode
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                        Text(mode.title)
                            .font(.system(size: 11.5 * scale, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(selected ? Color.primary.opacity(0.11) : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.045))
        )
    }

    // MARK: - Speech Workspace (Borderless Text Editor + Orange Play Button)

    private var speechWorkspace: some View {
        VStack(spacing: 12) {
            if case .error(let message) = playbackManager.state {
                errorBanner(message: message)
            }

            // Borderless text editor flowing directly on the Liquid Glass surface
            VStack(spacing: 5) {
                ZStack(alignment: .topLeading) {
                    if viewModel.inputText.isEmpty {
                        Text("Write or paste anything. VIXI speaks it directly through your trackpad.")
                            .font(.system(size: 14 * scale))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                    TextEditor(text: $viewModel.inputText)
                        .font(.system(size: 14 * scale))
                        .scrollContentBackground(.hidden)
                        .focused($isExpandedEditorFocused)
                        .padding(.horizontal, 0)
                        .padding(.vertical, 2)
                }
                .frame(height: shouldShowTranscript ? 82 : 146)
                .animation(.easeOut(duration: 0.16), value: viewModel.inputText.isEmpty)

                // Whisper-subtle hairline focus bar (no rectangular box or frame)
                Rectangle()
                    .fill(Color.primary.opacity(isExpandedEditorFocused ? 0.26 : 0.08))
                    .frame(height: isExpandedEditorFocused ? 1.2 : 0.75)
                    .animation(.easeOut(duration: 0.18), value: isExpandedEditorFocused)

                HStack {
                    Text("\(viewModel.inputText.count) \(viewModel.inputText.count == 1 ? "character" : "characters")")
                        .font(.system(size: 10.5 * scale))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()

                    Spacer()

                    if !viewModel.inputText.isEmpty {
                        Button("Clear") {
                            withAnimation(.easeOut(duration: 0.14)) {
                                viewModel.inputText = ""
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5 * scale, weight: .medium))
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                        .transition(.opacity)
                    }
                }
            }

            if shouldShowTranscript {
                transcriptSection
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            speechPlaybackControlsBar

            Divider().opacity(0.22)

            voiceAndTuningSection
        }
    }

    private var unsupportedHardwareBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(playbackManager.hardwareReport.statusSummary)
                    .font(.system(size: 11.5 * scale, weight: .semibold))
                if let rec = playbackManager.hardwareReport.recommendation {
                    Text(rec)
                        .font(.system(size: 11 * scale))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button("Diagnostics") { onOpenSettings() }
                .controlSize(.mini)
        }
        .padding(10)
        .liquidGlassWell(cornerRadius: 12)
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.85))
            Text(message)
                .font(.system(size: 11.5 * scale))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer()
            Button {
                playbackManager.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(VixiIconButtonStyle(diameter: 20, reduceMotion: reduceMotion))
            .help("Dismiss")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .liquidGlassWell(cornerRadius: 10)
    }

    private var transcriptSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(transcriptHeaderLabel)
                    .font(.system(size: 10 * scale, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.7)

                Spacer()

                if playbackManager.state == .playing && playbackManager.telemetry.formant1Hz > 0 {
                    Text(String(
                        format: "F0 %.0f Hz · F1 %.0f Hz · F2 %.0f Hz",
                        playbackManager.telemetry.fundamentalHz,
                        playbackManager.telemetry.formant1Hz,
                        playbackManager.telemetry.formant2Hz
                    ))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                }
            }

            SpokenTextView(
                text: playbackManager.spokenText,
                activeSegmentRange: playbackManager.activeSegmentRange,
                activeWordRange: playbackManager.activeWordRange,
                revealedCharacterCount: playbackManager.revealedCharacterCount,
                isPlaying: playbackManager.state == .playing
            )
            .frame(height: 58)
        }
        .padding(10)
        .liquidGlassWell(cornerRadius: 13)
    }

    private var speechPlaybackControlsBar: some View {
        VStack(spacing: 9) {
            ProgressView(value: playbackManager.progress)
                .progressViewStyle(.linear)
                .tint(.primary)
                .animation(.linear(duration: 0.08), value: playbackManager.progress)

            HStack(spacing: 10) {
                Button {
                    playbackManager.togglePlayPause(text: viewModel.inputText)
                } label: {
                    HStack(spacing: 6) {
                        if playbackManager.state == .preparing {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.72)
                                .tint(.white)
                        } else {
                            Image(systemName: playPauseIcon)
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        Text(playPauseTitle)
                            .font(.system(size: 12.5 * scale, weight: .semibold))
                    }
                    .frame(minWidth: 96)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                }
                .buttonStyle(VixiOrangeGlassButtonStyle(isPlaying: playbackManager.state == .playing, reduceMotion: reduceMotion))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!playbackManager.state.isActive && viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    playbackManager.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(VixiPillButtonStyle(prominent: false, reduceMotion: reduceMotion))
                .disabled(!playbackManager.state.isActive)
                .help("Stop immediately")

                Button {
                    playbackManager.restart()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(VixiPillButtonStyle(prominent: false, reduceMotion: reduceMotion))
                .disabled(playbackManager.spokenText.isEmpty)
                .help("Restart playback")

                Spacer()

                Text("\(Int((playbackManager.progress * 100).rounded()))%")
                    .font(.system(size: 11 * scale, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var voiceAndTuningSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Voice")
                    .font(.system(size: 11.5 * scale, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .leading)

                Picker("Voice", selection: Binding(
                    get: { settings.selectedVoiceIdentifier ?? playbackManager.availableVoices.first?.id ?? "" },
                    set: { settings.selectedVoiceIdentifier = $0 }
                )) {
                    ForEach(playbackManager.availableVoices) { voice in
                        Text(voice.displayLabel).tag(voice.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Button {
                    if let id = settings.selectedVoiceIdentifier ?? playbackManager.availableVoices.first?.id {
                        playbackManager.previewVoice(id: id)
                    }
                } label: {
                    Image(systemName: playbackManager.isPreviewingVoice ? "waveform" : "ear")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 28, height: 24)
                }
                .buttonStyle(VixiPillButtonStyle(prominent: false, reduceMotion: reduceMotion))
                .disabled(playbackManager.availableVoices.isEmpty)
                .help("Preview selected voice through trackpad")
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Speed")
                            .font(.system(size: 11 * scale, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.2f×", settings.playbackSpeed))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.playbackSpeed, in: 0.5...1.8, step: 0.05)
                        .controlSize(.small)
                        .tint(.primary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Intensity")
                            .font(.system(size: 11 * scale, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((settings.hapticIntensity * 100).rounded()))%")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.hapticIntensity, in: 0.2...1.0, step: 0.05)
                        .controlSize(.small)
                        .tint(.primary)
                }
            }
        }
    }

    // MARK: - Helpers

    private var effectiveTelemetry: HapticTelemetry {
        if playbackManager.state == .playing { return playbackManager.telemetry }
        if toneManager.isPlaying {
            return HapticTelemetry(
                segmentTime: toneManager.progress,
                segmentDuration: 1,
                fundamentalHz: toneManager.activeFrequencyHz,
                formant1Hz: toneManager.activeFrequencyHz,
                formant2Hz: 0,
                level: toneManager.activeLevel,
                isVoiced: true,
                totalActuations: 0
            )
        }
        if musicManager.isPlaying {
            return HapticTelemetry(
                segmentTime: musicManager.progress,
                segmentDuration: 1,
                fundamentalHz: musicManager.currentFrequencyHz,
                formant1Hz: musicManager.currentFrequencyHz,
                formant2Hz: 0,
                level: musicManager.activeLevel,
                isVoiced: true,
                totalActuations: 0
            )
        }
        return .idle
    }

    private var activeCompactPreview: String {
        switch playbackManager.state {
        case .preparing: return "Preparing trackpad voice…"
        case .paused: return "Paused — \(currentSegmentPreview)"
        default: return currentSegmentPreview
        }
    }

    private var currentSegmentPreview: String {
        let nsText = playbackManager.spokenText as NSString
        let range = playbackManager.activeSegmentRange
        if range.length > 0, range.location + range.length <= nsText.length {
            return nsText.substring(with: range)
        }
        return playbackManager.spokenText
    }

    private var compactPlayPauseSymbol: String {
        playbackManager.state == .playing ? "pause.fill" : "play.fill"
    }

    private var compactPlayPauseTooltip: String {
        switch playbackManager.state {
        case .playing: return "Pause"
        case .paused: return "Resume"
        case .preparing: return "Preparing…"
        default: return "Speak through trackpad"
        }
    }

    private var playPauseIcon: String {
        playbackManager.state == .playing ? "pause.fill" : "play.fill"
    }

    private var playPauseTitle: String {
        switch playbackManager.state {
        case .preparing: return "Preparing"
        case .playing: return "Pause"
        case .paused: return "Resume"
        case .idle, .error: return "Speak"
        }
    }

    private var transcriptHeaderLabel: String {
        switch playbackManager.state {
        case .preparing: return "Preparing Trackpad Voice"
        case .playing:
            if playbackManager.segments.count > 1 {
                return "Speaking · Segment \(playbackManager.currentSegmentIndex + 1) of \(playbackManager.segments.count)"
            }
            return "Speaking Through Trackpad"
        case .paused: return "Paused"
        case .idle: return "Last Spoken"
        case .error: return "Stopped"
        }
    }
}
