import Combine
import Foundation

/// Musical pitches tuned to the MacBook Force Touch trackpad's cleanest audible range (C5–C7 + Rest).
public enum MusicalPitch: String, CaseIterable, Identifiable, Codable, Sendable {
    case rest
    case c5, d5, e5, f5, g5, a5, b5
    case c6, d6, e6, f6, g6, a6, b6
    case c7

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rest: return "Rest"
        case .c5: return "C5"
        case .d5: return "D5"
        case .e5: return "E5"
        case .f5: return "F5"
        case .g5: return "G5"
        case .a5: return "A5"
        case .b5: return "B5"
        case .c6: return "C6"
        case .d6: return "D6"
        case .e6: return "E6"
        case .f6: return "F6"
        case .g6: return "G6"
        case .a6: return "A6"
        case .b6: return "B6"
        case .c7: return "C7"
        }
    }

    /// Exact equal-temperament frequency in Hz (`nil` for a rest).
    public var frequencyHz: Double? {
        guard let midi = midiNumber else { return nil }
        return 440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    public var midiNumber: Int? {
        switch self {
        case .rest: return nil
        case .c5: return 72
        case .d5: return 74
        case .e5: return 76
        case .f5: return 77
        case .g5: return 79
        case .a5: return 81
        case .b5: return 83
        case .c6: return 84
        case .d6: return 86
        case .e6: return 88
        case .f6: return 89
        case .g6: return 91
        case .a6: return 93
        case .b6: return 95
        case .c7: return 96
        }
    }

    /// Normalized vertical position (`0.0...1.0`) for piano-roll display.
    public var normalizedHeight: Double {
        guard let midi = midiNumber else { return 0.0 }
        return Double(midi - 72) / 24.0
    }
}

/// Musical note duration measured in beats (quarter note = 1.0 beat).
public enum NoteDuration: String, CaseIterable, Identifiable, Codable, Sendable {
    case sixteenth
    case eighth
    case quarter
    case half

    public var id: String { rawValue }

    public var beats: Double {
        switch self {
        case .sixteenth: return 0.25
        case .eighth: return 0.5
        case .quarter: return 1.0
        case .half: return 2.0
        }
    }

    public var shortLabel: String {
        switch self {
        case .sixteenth: return "1/16"
        case .eighth: return "1/8"
        case .quarter: return "1/4"
        case .half: return "1/2"
        }
    }

    public func seconds(atBPM bpm: Double) -> Double {
        let clampedBPM = min(220.0, max(40.0, bpm))
        return beats * (60.0 / clampedBPM)
    }
}

/// A single note or rest in a VIXI haptic melody sequence.
public struct MusicNote: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var pitch: MusicalPitch
    public var duration: NoteDuration

    public init(id: UUID = UUID(), pitch: MusicalPitch, duration: NoteDuration = .eighth) {
        self.id = id
        self.pitch = pitch
        self.duration = duration
    }
}

/// Original, non-copyrighted preset melodies engineered for Force Touch trackpad resonance.
public enum MelodyPreset: String, CaseIterable, Identifiable, Sendable {
    case vixiArpeggio
    case glassChime
    case pulseCadence
    case ascent
    case nocturne

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vixiArpeggio: return "VIXI Arpeggio"
        case .glassChime: return "Glass Chime"
        case .pulseCadence: return "Pulse Cadence"
        case .ascent: return "Ascent"
        case .nocturne: return "Nocturne"
        }
    }

    public var defaultBPM: Double {
        switch self {
        case .vixiArpeggio: return 126
        case .glassChime: return 110
        case .pulseCadence: return 132
        case .ascent: return 120
        case .nocturne: return 96
        }
    }

    public var notes: [MusicNote] {
        switch self {
        case .vixiArpeggio:
            return [
                MusicNote(pitch: .a5, duration: .eighth),
                MusicNote(pitch: .c6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .eighth),
                MusicNote(pitch: .a6, duration: .quarter),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .eighth),
                MusicNote(pitch: .c6, duration: .quarter),
                MusicNote(pitch: .rest, duration: .eighth),
                MusicNote(pitch: .e6, duration: .eighth),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .a6, duration: .eighth),
                MusicNote(pitch: .c7, duration: .half)
            ]
        case .glassChime:
            return [
                MusicNote(pitch: .e6, duration: .quarter),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .b6, duration: .quarter),
                MusicNote(pitch: .rest, duration: .eighth),
                MusicNote(pitch: .a6, duration: .eighth),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .half)
            ]
        case .pulseCadence:
            return [
                MusicNote(pitch: .c6, duration: .eighth),
                MusicNote(pitch: .c6, duration: .eighth),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .rest, duration: .eighth),
                MusicNote(pitch: .a6, duration: .eighth),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .quarter),
                MusicNote(pitch: .d6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .eighth),
                MusicNote(pitch: .c6, duration: .quarter)
            ]
        case .ascent:
            return [
                MusicNote(pitch: .c5, duration: .eighth),
                MusicNote(pitch: .e5, duration: .eighth),
                MusicNote(pitch: .g5, duration: .eighth),
                MusicNote(pitch: .c6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .eighth),
                MusicNote(pitch: .g6, duration: .eighth),
                MusicNote(pitch: .c7, duration: .half)
            ]
        case .nocturne:
            return [
                MusicNote(pitch: .a5, duration: .quarter),
                MusicNote(pitch: .e6, duration: .quarter),
                MusicNote(pitch: .f6, duration: .eighth),
                MusicNote(pitch: .e6, duration: .eighth),
                MusicNote(pitch: .d6, duration: .quarter),
                MusicNote(pitch: .rest, duration: .eighth),
                MusicNote(pitch: .c6, duration: .eighth),
                MusicNote(pitch: .b5, duration: .quarter),
                MusicNote(pitch: .a5, duration: .half)
            ]
        }
    }
}

/// Manages the editable sequence of musical notes in VIXI's composer.
@MainActor
public final class NoteSequenceManager: ObservableObject {
    @Published public var notes: [MusicNote]
    @Published public var selectedNoteID: UUID?

    public init(preset: MelodyPreset = .vixiArpeggio) {
        let initial = preset.notes
        self.notes = initial
        self.selectedNoteID = initial.first?.id
    }

    public func append(pitch: MusicalPitch, duration: NoteDuration = .eighth) {
        let note = MusicNote(pitch: pitch, duration: duration)
        notes.append(note)
        selectedNoteID = note.id
    }

    public func remove(id: UUID) {
        notes.removeAll { $0.id == id }
        if selectedNoteID == id {
            selectedNoteID = notes.last?.id
        }
    }

    public func updatePitch(id: UUID, pitch: MusicalPitch) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].pitch = pitch
    }

    public func updateDuration(id: UUID, duration: NoteDuration) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].duration = duration
    }

    public func loadPreset(_ preset: MelodyPreset) {
        let loaded = preset.notes
        notes = loaded
        selectedNoteID = loaded.first?.id
    }

    public func clear() {
        notes.removeAll()
        selectedNoteID = nil
    }

    /// Converts the note sequence into `ToneSegment`s with crisp inter-note articulation gaps.
    public func compileSegments(bpm: Double) -> [(noteIndex: Int, segment: ToneSegment)] {
        var compiled: [(Int, ToneSegment)] = []
        for (idx, note) in notes.enumerated() {
            let dur = note.duration.seconds(atBPM: bpm)
            if let hz = note.pitch.frequencyHz {
                // 88% sounding + 12% subtle articulation gap so repeated notes are distinct
                let soundDur = max(0.03, dur * 0.88)
                let gapDur = max(0.012, dur - soundDur)
                compiled.append((idx, ToneSegment(hz: hz, durationSeconds: soundDur, level: 0.94)))
                compiled.append((idx, .rest(durationSeconds: gapDur)))
            } else {
                compiled.append((idx, .rest(durationSeconds: dur)))
            }
        }
        return compiled
    }
}

/// Plays composed melodies and note previews through the shared Force Touch trackpad engine.
@MainActor
public final class MusicPlaybackManager: ObservableObject {
    @Published public var bpm: Double = MelodyPreset.vixiArpeggio.defaultBPM {
        didSet {
            let clamped = min(200.0, max(60.0, bpm))
            if clamped != bpm { bpm = clamped }
        }
    }
    @Published public var loopEnabled: Bool = false
    @Published public var selectedPreset: MelodyPreset = .vixiArpeggio

    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var currentNoteIndex: Int? = nil
    @Published public private(set) var currentNoteLabel: String = "—"
    @Published public private(set) var currentFrequencyHz: Double = 0.0
    @Published public private(set) var activeLevel: Float = 0.0
    @Published public private(set) var progress: Double = 0.0
    @Published public private(set) var errorMessage: String? = nil

    public let sequence: NoteSequenceManager
    public var onWillStartPlayback: (() -> Void)?

    private let engine: HapticEngine
    private let processor: HapticToneProcessor
    private let settings: SettingsManager
    private var playbackTask: Task<Void, Never>?
    private var sessionToken = UUID()

    public init(
        engine: HapticEngine,
        settings: SettingsManager,
        sequence: NoteSequenceManager? = nil,
        useRealTimeClock: Bool = true
    ) {
        self.engine = engine
        self.processor = HapticToneProcessor(engine: engine, useRealTimeClock: useRealTimeClock)
        self.settings = settings
        self.sequence = sequence ?? NoteSequenceManager()
    }

    public func loadPreset(_ preset: MelodyPreset) {
        stop()
        selectedPreset = preset
        bpm = preset.defaultBPM
        sequence.loadPreset(preset)
    }

    public func togglePlay() {
        if isPlaying {
            stop()
        } else {
            play()
        }
    }

    public func play() {
        guard !sequence.notes.isEmpty else {
            errorMessage = "Add at least one note to play a melody."
            return
        }

        onWillStartPlayback?()
        stop()

        if let safety = engine.actuator as? HardwareSafetyEngine {
            do {
                try safety.beginSession(mode: .music)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }

        let token = UUID()
        sessionToken = token
        errorMessage = nil
        isPlaying = true
        progress = 0.0
        engine.prepareForPlayback()

        let preferExternal = settings.preferExternalTrackpad
        let proc = processor

        playbackTask = Task { [weak self] in
            guard let self else { return }
            do {
                repeat {
                    guard self.sessionToken == token, !Task.isCancelled else { break }

                    let notesSnapshot = self.sequence.notes
                    let compiled = self.sequence.compileSegments(bpm: self.bpm)
                    let segments = compiled.map(\.segment)
                    let noteIndexMap = compiled.map(\.noteIndex)
                    let master = Float(self.settings.hapticIntensity)

                    let completed = try await Task.detached(priority: .userInitiated) { [weak self] in
                        try proc.playSegments(
                            segments,
                            masterIntensity: master,
                            preferExternal: preferExternal
                        ) { telemetry in
                            Task { @MainActor [weak self] in
                                guard let self, self.sessionToken == token else { return }
                                self.currentFrequencyHz = telemetry.frequencyHz
                                self.activeLevel = telemetry.level
                                self.progress = telemetry.totalSeconds > 0
                                    ? min(1.0, telemetry.elapsedSeconds / telemetry.totalSeconds)
                                    : 1.0
                                if telemetry.segmentIndex >= 0 && telemetry.segmentIndex < noteIndexMap.count {
                                    let noteIdx = noteIndexMap[telemetry.segmentIndex]
                                    self.currentNoteIndex = noteIdx
                                    if noteIdx < notesSnapshot.count {
                                        self.currentNoteLabel = notesSnapshot[noteIdx].pitch.displayName
                                    }
                                }
                            }
                        }
                    }.value

                    if !completed || self.sessionToken != token || Task.isCancelled {
                        break
                    }
                } while self.loopEnabled && self.sessionToken == token

                if self.sessionToken == token {
                    self.engine.closeHardware()
                    self.isPlaying = false
                    self.currentNoteIndex = nil
                    self.currentFrequencyHz = 0
                    self.activeLevel = 0
                    self.progress = self.loopEnabled ? 0 : 1.0
                }
            } catch {
                if self.sessionToken == token {
                    self.engine.closeHardware()
                    self.isPlaying = false
                    self.currentNoteIndex = nil
                    self.currentFrequencyHz = 0
                    self.activeLevel = 0
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// Plays a quick single-note preview when the user taps a note in the composer.
    public func previewNote(_ pitch: MusicalPitch) {
        guard let hz = pitch.frequencyHz else { return }
        onWillStartPlayback?()
        stop()
        if let safety = engine.actuator as? HardwareSafetyEngine {
            do {
                try safety.beginSession(mode: .music)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }

        let token = UUID()
        sessionToken = token
        currentNoteLabel = pitch.displayName
        currentFrequencyHz = hz
        engine.prepareForPlayback()

        let seg = ToneSegment(hz: hz, durationSeconds: 0.14, level: 0.90)
        let master = Float(settings.hapticIntensity)
        let preferExternal = settings.preferExternalTrackpad
        let proc = processor

        playbackTask = Task { [weak self] in
            guard let self else { return }
            _ = try? await Task.detached(priority: .userInitiated) {
                try proc.playSegments([seg], masterIntensity: master, preferExternal: preferExternal)
            }.value
            if self.sessionToken == token {
                self.engine.closeHardware()
                self.currentFrequencyHz = 0
            }
        }
    }

    public func stop() {
        sessionToken = UUID()
        engine.closeHardware()
        playbackTask?.cancel()
        playbackTask = nil
        isPlaying = false
        currentNoteIndex = nil
        currentNoteLabel = "—"
        currentFrequencyHz = 0
        activeLevel = 0
        progress = 0
    }
}
