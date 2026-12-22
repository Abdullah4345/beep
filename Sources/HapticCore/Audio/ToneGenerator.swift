import Combine
import Foundation

/// Built-in tone & notification presets engineered for the Force Touch trackpad's acoustic response.
public enum TonePreset: String, CaseIterable, Identifiable, Sendable {
    case lowTone
    case highTone
    case shortBeep
    case doubleBeep
    case tripleBeep
    case longBeep
    case risingTone
    case fallingTone
    case notificationTone
    case alertTone

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .lowTone: return "Low Tone"
        case .highTone: return "High Tone"
        case .shortBeep: return "Short Beep"
        case .doubleBeep: return "Double Beep"
        case .tripleBeep: return "Triple Beep"
        case .longBeep: return "Long Beep"
        case .risingTone: return "Rising Tone"
        case .fallingTone: return "Falling Tone"
        case .notificationTone: return "Notification"
        case .alertTone: return "Alert"
        }
    }

    public var symbol: String {
        switch self {
        case .lowTone: return "arrow.down.to.line"
        case .highTone: return "arrow.up.to.line"
        case .shortBeep: return "dot.radiowaves.right"
        case .doubleBeep: return "waveform.path.ecg"
        case .tripleBeep: return "ellipsis"
        case .longBeep: return "minus"
        case .risingTone: return "arrow.up.right"
        case .fallingTone: return "arrow.down.right"
        case .notificationTone: return "bell"
        case .alertTone: return "exclamationmark.triangle"
        }
    }

    public var segments: [ToneSegment] {
        switch self {
        case .lowTone:
            return [ToneSegment(hz: 220, durationSeconds: 0.45, level: 0.95)]
        case .highTone:
            return [ToneSegment(hz: 1760, durationSeconds: 0.45, level: 0.90)]
        case .shortBeep:
            return [ToneSegment(hz: 1046.5, durationSeconds: 0.12, level: 0.92)]
        case .doubleBeep:
            return [
                ToneSegment(hz: 1046.5, durationSeconds: 0.11, level: 0.92),
                .rest(durationSeconds: 0.08),
                ToneSegment(hz: 1046.5, durationSeconds: 0.11, level: 0.92)
            ]
        case .tripleBeep:
            return [
                ToneSegment(hz: 1174.66, durationSeconds: 0.09, level: 0.90),
                .rest(durationSeconds: 0.07),
                ToneSegment(hz: 1174.66, durationSeconds: 0.09, level: 0.90),
                .rest(durationSeconds: 0.07),
                ToneSegment(hz: 1174.66, durationSeconds: 0.09, level: 0.90)
            ]
        case .longBeep:
            return [ToneSegment(hz: 880, durationSeconds: 0.90, level: 0.90)]
        case .risingTone:
            return [ToneSegment(sweepFrom: 320, to: 1800, durationSeconds: 0.65, level: 0.92)]
        case .fallingTone:
            return [ToneSegment(sweepFrom: 1800, to: 320, durationSeconds: 0.65, level: 0.92)]
        case .notificationTone:
            return [
                ToneSegment(hz: 880, durationSeconds: 0.11, level: 0.88),
                .rest(durationSeconds: 0.04),
                ToneSegment(hz: 1318.51, durationSeconds: 0.18, level: 0.94)
            ]
        case .alertTone:
            return [
                ToneSegment(hz: 1567.98, durationSeconds: 0.10, level: 0.96),
                .rest(durationSeconds: 0.05),
                ToneSegment(hz: 1046.50, durationSeconds: 0.10, level: 0.96),
                .rest(durationSeconds: 0.05),
                ToneSegment(hz: 1567.98, durationSeconds: 0.16, level: 0.96)
            ]
        }
    }

    public var representativeHz: Double {
        segments.first(where: { !$0.isRest })?.startHz ?? 880
    }

    public var totalDuration: Double {
        segments.reduce(0.0) { $0 + $1.durationSeconds }
    }
}

/// Manages custom and preset haptic tone generation using the shared trackpad engine.
@MainActor
public final class TonePlaybackManager: ObservableObject {
    @Published public var frequencyHz: Double = 1046.5 {
        didSet {
            let clamped = min(HapticToneProcessor.maxFrequencyHz, max(HapticToneProcessor.minFrequencyHz, frequencyHz))
            if clamped != frequencyHz { frequencyHz = clamped }
        }
    }
    @Published public var durationSeconds: Double = 0.35 {
        didSet {
            let clamped = min(3.0, max(0.06, durationSeconds))
            if clamped != durationSeconds { durationSeconds = clamped }
        }
    }
    @Published public var intensity: Double = 0.90 {
        didSet {
            let clamped = min(1.0, max(0.15, intensity))
            if clamped != intensity { intensity = clamped }
        }
    }

    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var progress: Double = 0.0
    @Published public private(set) var activeFrequencyHz: Double = 0.0
    @Published public private(set) var activeLevel: Float = 0.0
    @Published public private(set) var activePreset: TonePreset? = nil
    @Published public private(set) var errorMessage: String? = nil

    public var onWillStartPlayback: (() -> Void)?

    private let engine: HapticEngine
    private let processor: HapticToneProcessor
    private let settings: SettingsManager
    private var playbackTask: Task<Void, Never>?
    private var sessionToken = UUID()

    public init(engine: HapticEngine, settings: SettingsManager, useRealTimeClock: Bool = true) {
        self.engine = engine
        self.processor = HapticToneProcessor(engine: engine, useRealTimeClock: useRealTimeClock)
        self.settings = settings
    }

    public func playCustomTone() {
        let seg = ToneSegment(hz: frequencyHz, durationSeconds: durationSeconds, level: 1.0)
        startPattern([seg], preset: nil)
    }

    public func previewTone() {
        let seg = ToneSegment(hz: frequencyHz, durationSeconds: min(0.16, durationSeconds), level: 0.85)
        startPattern([seg], preset: nil)
    }

    public func playPreset(_ preset: TonePreset) {
        frequencyHz = preset.representativeHz
        durationSeconds = min(3.0, max(0.06, preset.totalDuration))
        startPattern(preset.segments, preset: preset)
    }

    public func togglePlayCustom() {
        if isPlaying {
            stop()
        } else {
            playCustomTone()
        }
    }

    public func stop() {
        sessionToken = UUID()
        engine.closeHardware()
        playbackTask?.cancel()
        playbackTask = nil
        isPlaying = false
        progress = 0.0
        activeFrequencyHz = 0.0
        activeLevel = 0.0
        activePreset = nil
    }

    /// Nearest musical note name (e.g. "C6", "A5") for the current custom frequency.
    public var nearestNoteLabel: String {
        Self.noteName(for: frequencyHz)
    }

    public static func noteName(for hz: Double) -> String {
        guard hz > 20 else { return "—" }
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let midi = Int((69.0 + 12.0 * log2(hz / 440.0)).rounded())
        let note = names[((midi % 12) + 12) % 12]
        let octave = (midi / 12) - 1
        return "\(note)\(octave)"
    }

    private func startPattern(_ segments: [ToneSegment], preset: TonePreset?) {
        onWillStartPlayback?()
        stop()

        if let safety = engine.actuator as? HardwareSafetyEngine {
            do {
                try safety.beginSession(mode: .tones)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }

        let token = UUID()
        sessionToken = token
        errorMessage = nil
        isPlaying = true
        activePreset = preset
        progress = 0.0
        engine.prepareForPlayback()

        let master = Float(intensity)
        let preferExternal = settings.preferExternalTrackpad
        let proc = processor

        playbackTask = Task { [weak self] in
            guard let self else { return }
            do {
                let completed = try await Task.detached(priority: .userInitiated) { [weak self] in
                    try proc.playSegments(
                        segments,
                        masterIntensity: master,
                        preferExternal: preferExternal
                    ) { telemetry in
                        Task { @MainActor [weak self] in
                            guard let self, self.sessionToken == token else { return }
                            self.activeFrequencyHz = telemetry.frequencyHz
                            self.activeLevel = telemetry.level
                            self.progress = telemetry.totalSeconds > 0
                                ? min(1.0, telemetry.elapsedSeconds / telemetry.totalSeconds)
                                : 1.0
                        }
                    }
                }.value

                if self.sessionToken == token {
                    self.engine.closeHardware()
                    self.isPlaying = false
                    self.activeFrequencyHz = 0
                    self.activeLevel = 0
                    self.activePreset = nil
                    if completed { self.progress = 1.0 }
                }
            } catch {
                if self.sessionToken == token {
                    self.engine.closeHardware()
                    self.isPlaying = false
                    self.activeFrequencyHz = 0
                    self.activeLevel = 0
                    self.activePreset = nil
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}
