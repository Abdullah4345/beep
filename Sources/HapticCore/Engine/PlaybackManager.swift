import Combine
import Foundation

public enum PlaybackState: Equatable, Sendable {
    case idle
    case preparing
    case playing
    case paused
    case error(String)

    public var isActive: Bool {
        switch self {
        case .preparing, .playing, .paused: return true
        case .idle, .error: return false
        }
    }
}

/// Coordinates text segmentation, off-speaker synthesis, LPC analysis, pipelined haptic playback,
/// and live word/sentence progress tracking for the UI.
@MainActor
public final class PlaybackManager: ObservableObject {
    @Published public private(set) var state: PlaybackState = .idle
    @Published public private(set) var spokenText: String = ""
    @Published public private(set) var segments: [TextSegment] = []
    @Published public private(set) var currentSegmentIndex: Int = 0
    @Published public private(set) var activeSegmentRange: NSRange = NSRange(location: 0, length: 0)
    @Published public private(set) var activeWordRange: NSRange = NSRange(location: 0, length: 0)
    @Published public private(set) var revealedCharacterCount: Int = 0
    @Published public private(set) var progress: Double = 0.0
    @Published public private(set) var telemetry: HapticTelemetry = .idle
    @Published public private(set) var availableVoices: [SystemVoiceInfo] = []
    @Published public private(set) var hardwareReport: HardwareDiagnosticsReport
    @Published public private(set) var speakersMuted: Bool? = nil
    @Published public private(set) var isPreviewingVoice: Bool = false

    public let settings: SettingsManager
    public let engine: HapticEngine
    public let synthesizer: SpeechSynthesizerProtocol
    public let analyzer: SpeechAnalyzer
    /// Invoked right before Speech playback starts so Tones/Music stop and never contend for the trackpad.
    public var onWillStartPlayback: (() -> Void)?

    private let compatibilityChecker: HardwareCompatibilityChecker
    private var playbackTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var sessionToken: UUID = UUID()

    public init(
        settings: SettingsManager,
        actuator: TrackpadActuatorProtocol = MultitouchTrackpadController(),
        synthesizer: SpeechSynthesizerProtocol = AVSpeechEngine(),
        analyzer: SpeechAnalyzer = SpeechAnalyzer(),
        useRealTimeClock: Bool = true
    ) {
        self.settings = settings
        self.engine = HapticEngine(actuator: actuator, useRealTimeClock: useRealTimeClock)
        self.synthesizer = synthesizer
        self.analyzer = analyzer
        self.compatibilityChecker = HardwareCompatibilityChecker(actuator: actuator)
        self.hardwareReport = compatibilityChecker.evaluate()
        self.availableVoices = synthesizer.availableVoices()
        self.speakersMuted = AudioOutputMonitor.areSpeakersMuted()

        // Ensure default selected voice points to an installed voice if none chosen yet.
        if settings.selectedVoiceIdentifier == nil, let first = availableVoices.first {
            settings.selectedVoiceIdentifier = first.id
        }

        // Keep live engine intensity and profile synced with user adjustments even mid-speech.
        engine.intensity = Float(settings.hapticIntensity)
        engine.profile = settings.processingProfile

        settings.$hapticIntensity
            .sink { [weak self] value in
                self?.engine.intensity = Float(value)
            }
            .store(in: &cancellables)

        settings.$processingProfile
            .sink { [weak self] profile in
                self?.engine.profile = profile
            }
            .store(in: &cancellables)
    }

    public func refreshDiagnostics() {
        hardwareReport = compatibilityChecker.evaluate()
        speakersMuted = AudioOutputMonitor.areSpeakersMuted()
    }

    public func refreshVoices() {
        availableVoices = synthesizer.availableVoices()
    }

    public func play(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            stop()
            state = .error("Enter some text for your trackpad to speak.")
            return
        }

        // Guard against rapid double-clicks starting duplicate sessions while already preparing the same text.
        if state == .preparing && spokenText == text {
            return
        }

        onWillStartPlayback?()
        stop()
        refreshDiagnostics()

        if let safety = engine.actuator as? HardwareSafetyEngine {
            do {
                try safety.beginSession(mode: .speech)
            } catch {
                state = .error(error.localizedDescription)
                return
            }
        }

        let parsedSegments = TextSegmenter.segment(text)
        guard !parsedSegments.isEmpty else {
            state = .error("Enter some text for your trackpad to speak.")
            return
        }

        let token = UUID()
        sessionToken = token
        spokenText = text
        segments = parsedSegments
        currentSegmentIndex = 0
        activeSegmentRange = parsedSegments[0].range
        activeWordRange = NSRange(location: parsedSegments[0].range.location, length: 0)
        revealedCharacterCount = 0
        progress = 0
        telemetry = .idle
        isPreviewingVoice = false
        state = .preparing

        engine.prepareForPlayback()
        engine.resetActuationCounter()

        let voiceID = settings.selectedVoiceIdentifier
        let speed = settings.playbackSpeed
        let preferExternal = settings.preferExternalTrackpad

        playbackTask = Task { [weak self] in
            guard let self else { return }
            await self.runStreamingPlayback(
                token: token,
                segments: parsedSegments,
                voiceID: voiceID,
                speed: speed,
                preferExternal: preferExternal
            )
        }
    }

    public func togglePlayPause(text: String) {
        switch state {
        case .playing:
            pause()
        case .paused:
            resume()
        case .preparing:
            // Ignore rapid extra taps while speech synthesis is initializing; Stop cancels explicitly.
            break
        case .idle, .error:
            play(text: text)
        }
    }

    public func pause() {
        guard state == .playing else { return }
        engine.pause()
        state = .paused
    }

    public func resume() {
        guard state == .paused else { return }
        engine.resume()
        state = .playing
    }

    public func stop() {
        sessionToken = UUID()
        engine.closeHardware()
        playbackTask?.cancel()
        playbackTask = nil
        isPreviewingVoice = false
        telemetry = .idle
        progress = 0
        revealedCharacterCount = 0
        activeWordRange = NSRange(location: 0, length: 0)
        state = .idle
    }

    public func restart() {
        guard !spokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        play(text: spokenText)
    }

    /// Previews a voice directly through the Force Touch trackpad haptic engine.
    public func previewVoice(id: String) {
        let voiceName = availableVoices.first(where: { $0.id == id })?.name ?? "this voice"
        onWillStartPlayback?()
        stop()
        if let safety = engine.actuator as? HardwareSafetyEngine {
            do {
                try safety.beginSession(mode: .speech)
            } catch {
                state = .error(error.localizedDescription)
                return
            }
        }

        let token = UUID()
        sessionToken = token
        isPreviewingVoice = true
        state = .preparing
        engine.prepareForPlayback()

        let speed = settings.playbackSpeed
        let preferExternal = settings.preferExternalTrackpad
        let sampleLine = "Hello, I am \(voiceName)."
        let previewSegments = TextSegmenter.segment(sampleLine)

        playbackTask = Task { [weak self] in
            guard let self else { return }
            await self.runStreamingPlayback(
                token: token,
                segments: previewSegments,
                voiceID: id,
                speed: speed,
                preferExternal: preferExternal
            )
            if self.sessionToken == token {
                self.isPreviewingVoice = false
            }
        }
    }

    /// Plays a short three-note haptic chime to test trackpad hardware responsiveness.
    public func playDiagnosticChime() {
        onWillStartPlayback?()
        stop()
        let token = UUID()
        sessionToken = token
        let preferExternal = settings.preferExternalTrackpad

        playbackTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try self.engine.playTestChime(preferExternal: preferExternal)
                }.value
            } catch {
                if self.sessionToken == token {
                    self.state = .error(error.localizedDescription)
                }
            }
        }
    }

    /// Stops any active playback and closes the hardware actuator handle cleanly (e.g. on app quit).
    public func shutdown() {
        stop()
        engine.closeHardware()
    }

    // MARK: - Pipelined Segment Synthesis & Playback

    private struct PreparedSegment: Sendable {
        let segment: TextSegment
        let analyzed: AnalyzedSpeech
        let wordMarkers: [WordTimingMarker]
    }

    private func prepareSegment(
        _ segment: TextSegment,
        voiceID: String?,
        speed: Double
    ) async throws -> PreparedSegment {
        let audio = try await synthesizer.synthesize(
            text: segment.text,
            voiceIdentifier: voiceID,
            speedMultiplier: speed
        )
        let analyzerRef = self.analyzer
        let analyzed = await Task.detached(priority: .userInitiated) {
            analyzerRef.analyze(samples: audio.samples, sampleRate: audio.sampleRate)
        }.value
        return PreparedSegment(segment: segment, analyzed: analyzed, wordMarkers: audio.wordMarkers)
    }

    private func runStreamingPlayback(
        token: UUID,
        segments: [TextSegment],
        voiceID: String?,
        speed: Double,
        preferExternal: Bool
    ) async {
        do {
            // Verify hardware availability upfront before synthesizing.
            _ = try engine.ensureOpen(preferExternal: preferExternal)

            var nextTask: Task<PreparedSegment, Error>? = Task {
                try await self.prepareSegment(segments[0], voiceID: voiceID, speed: speed)
            }

            let totalChars = max(1, segments.reduce(0) { $0 + $1.range.length })
            var completedChars = 0

            for idx in segments.indices {
                guard sessionToken == token, !Task.isCancelled else {
                    nextTask?.cancel()
                    return
                }

                guard let currentPrepTask = nextTask else { break }

                // Pipeline: start preparing the next segment while awaiting/playing the current one.
                if idx + 1 < segments.count {
                    let upcoming = segments[idx + 1]
                    nextTask = Task {
                        try await self.prepareSegment(upcoming, voiceID: voiceID, speed: speed)
                    }
                } else {
                    nextTask = nil
                }

                let prepared = try await currentPrepTask.value
                guard sessionToken == token, !Task.isCancelled else {
                    nextTask?.cancel()
                    return
                }

                currentSegmentIndex = idx
                activeSegmentRange = prepared.segment.range
                if state != .paused {
                    state = .playing
                }

                let segLength = max(1, prepared.segment.range.length)
                let baseCompletedChars = completedChars
                let engineRef = self.engine

                let finishedNormally = try await Task.detached(priority: .userInitiated) { [weak self] in
                    try engineRef.playSpeech(prepared.analyzed, preferExternal: preferExternal) { telemetry in
                        Task { @MainActor [weak self] in
                            guard let self, self.sessionToken == token else { return }
                            self.handleTelemetry(
                                telemetry,
                                prepared: prepared,
                                baseCompletedChars: baseCompletedChars,
                                segmentCharLength: segLength,
                                totalChars: totalChars
                            )
                        }
                    }
                }.value

                guard finishedNormally, sessionToken == token, !Task.isCancelled else {
                    nextTask?.cancel()
                    return
                }

                completedChars += segLength
                revealedCharacterCount = prepared.segment.range.location + prepared.segment.range.length
                progress = min(1.0, Double(completedChars) / Double(totalChars))
            }

            if sessionToken == token {
                progress = 1.0
                if let last = segments.last {
                    revealedCharacterCount = last.range.location + last.range.length
                    activeWordRange = NSRange(location: revealedCharacterCount, length: 0)
                }
                telemetry = .idle
                engine.closeHardware()
                state = .idle
            }
        } catch is CancellationError {
            if sessionToken == token {
                telemetry = .idle
                engine.closeHardware()
                state = .idle
            }
        } catch {
            if sessionToken == token {
                telemetry = .idle
                engine.closeHardware()
                state = .error(error.localizedDescription)
            }
        }
    }

    private func handleTelemetry(
        _ telemetry: HapticTelemetry,
        prepared: PreparedSegment,
        baseCompletedChars: Int,
        segmentCharLength: Int,
        totalChars: Int
    ) {
        self.telemetry = telemetry

        let frac = prepared.analyzed.duration > 0
            ? min(1.0, max(0.0, telemetry.segmentTime / prepared.analyzed.duration))
            : 1.0
        self.progress = min(1.0, (Double(baseCompletedChars) + frac * Double(segmentCharLength)) / Double(totalChars))

        let segmentStart = prepared.segment.range.location
        let adjustedAudioTime = telemetry.segmentTime + prepared.analyzed.leadingTrimSeconds

        // Prefer exact AVSpeechSynthesizer word markers when available; fall back to proportional character progress.
        if let activeMarker = prepared.wordMarkers.last(where: { $0.timeOffset <= adjustedAudioTime + 0.04 }) {
            let globalRange = NSRange(
                location: segmentStart + activeMarker.range.location,
                length: activeMarker.range.length
            )
            self.activeWordRange = globalRange
            self.revealedCharacterCount = max(self.revealedCharacterCount, globalRange.location + globalRange.length)
        } else {
            let approxOffset = Int((frac * Double(segmentCharLength)).rounded())
            let revealed = segmentStart + min(segmentCharLength, approxOffset)
            self.revealedCharacterCount = max(self.revealedCharacterCount, revealed)
            self.activeWordRange = NSRange(location: segmentStart, length: min(segmentCharLength, max(1, approxOffset)))
        }
    }
}
