import AVFoundation
import Foundation

/// Metadata describing an installed macOS system voice.
public struct SystemVoiceInfo: Equatable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let language: String
    public let isEnhanced: Bool

    public var displayLabel: String {
        isEnhanced ? "\(name) (\(language) · Enhanced)" : "\(name) (\(language))"
    }

    public init(id: String, name: String, language: String, isEnhanced: Bool) {
        self.id = id
        self.name = name
        self.language = language
        self.isEnhanced = isEnhanced
    }
}

/// Maps a spoken character range in a segment to its audio timestamp (in seconds).
public struct WordTimingMarker: Equatable, Sendable {
    /// Range within the segment's `NSString` (UTF-16 offsets).
    public let range: NSRange
    /// Time offset in seconds from the start of the synthesized segment audio.
    public let timeOffset: Double

    public init(range: NSRange, timeOffset: Double) {
        self.range = range
        self.timeOffset = timeOffset
    }
}

/// In-memory synthesized speech audio (never played through speakers).
public struct SynthesizedAudio: Equatable, Sendable {
    public let samples: [Float]
    public let sampleRate: Double
    public let wordMarkers: [WordTimingMarker]

    public var duration: Double {
        sampleRate > 0 ? Double(samples.count) / sampleRate : 0
    }

    public init(samples: [Float], sampleRate: Double, wordMarkers: [WordTimingMarker] = []) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.wordMarkers = wordMarkers
    }
}

public enum SpeechSynthesisError: LocalizedError, Equatable, Sendable {
    case emptyText
    case synthesisTimedOut
    case synthesisCancelled
    case noAudioProduced

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            return "No text to speak."
        case .synthesisTimedOut:
            return "Speech synthesis timed out while preparing audio."
        case .synthesisCancelled:
            return "Speech synthesis was cancelled."
        case .noAudioProduced:
            return "macOS speech synthesis produced no audio for the selected voice."
        }
    }
}

/// Abstraction for off-speaker speech synthesis.
public protocol SpeechSynthesizerProtocol: Sendable {
    /// Lists available macOS system voices sorted with user-locale and enhanced voices prioritized.
    func availableVoices() -> [SystemVoiceInfo]

    /// Synthesizes `text` into 16 kHz mono PCM samples in memory without playing through speakers.
    /// - Parameters:
    ///   - text: Text segment to synthesize.
    ///   - voiceIdentifier: Optional `AVSpeechSynthesisVoice.identifier`.
    ///   - speedMultiplier: Playback rate multiplier (1.0 = normal, 0.5 = slow, 1.8 = fast).
    func synthesize(text: String, voiceIdentifier: String?, speedMultiplier: Double) async throws -> SynthesizedAudio
}

/// Deterministic mock speech synthesizer for fast, hardware-independent unit tests.
public final class MockSpeechSynthesizer: SpeechSynthesizerProtocol, @unchecked Sendable {
    public var simulatedVoices: [SystemVoiceInfo]
    public var simulatedDelaySeconds: Double
    public var simulatedError: SpeechSynthesisError?

    public init(
        voices: [SystemVoiceInfo] = [
            SystemVoiceInfo(id: "com.apple.voice.compact.en-US.Samantha", name: "Samantha", language: "en-US", isEnhanced: false),
            SystemVoiceInfo(id: "com.apple.voice.enhanced.en-GB.Daniel", name: "Daniel", language: "en-GB", isEnhanced: true)
        ],
        delaySeconds: Double = 0.0,
        error: SpeechSynthesisError? = nil
    ) {
        self.simulatedVoices = voices
        self.simulatedDelaySeconds = delaySeconds
        self.simulatedError = error
    }

    public func availableVoices() -> [SystemVoiceInfo] {
        simulatedVoices
    }

    public func synthesize(text: String, voiceIdentifier: String?, speedMultiplier: Double) async throws -> SynthesizedAudio {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SpeechSynthesisError.emptyText }
        if let err = simulatedError { throw err }

        if simulatedDelaySeconds > 0 {
            try await Task.sleep(nanoseconds: UInt64(simulatedDelaySeconds * 1_000_000_000))
        }

        // Generate synthetic vowel-like waveform (~130 Hz fundamental with F1=550 Hz, F2=1650 Hz harmonics)
        let sr = 16000.0
        let speed = max(0.5, min(2.0, speedMultiplier))
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        let duration = max(0.25, Double(words.count) * 0.16 / speed)
        let count = Int(duration * sr)
        var samples = [Float](repeating: 0, count: count)

        for i in 0..<count {
            let t = Double(i) / sr
            let env = Float(min(1.0, min(t / 0.02, (duration - t) / 0.02)))
            let f0 = 130.0
            let phase = 2.0 * Double.pi * f0 * t
            let signal = 0.45 * sin(phase)
                + 0.35 * sin(2.0 * Double.pi * 550.0 * t)
                + 0.25 * sin(2.0 * Double.pi * 1650.0 * t)
            samples[i] = Float(signal) * env * 0.7
        }

        var markers: [WordTimingMarker] = []
        let nsText = text as NSString
        var searchLocation = 0
        let step = duration / Double(max(1, words.count))
        for (idx, word) in words.enumerated() {
            let wordStr = String(word)
            let range = nsText.range(of: wordStr, options: [], range: NSRange(location: searchLocation, length: max(0, nsText.length - searchLocation)))
            if range.location != NSNotFound {
                markers.append(WordTimingMarker(range: range, timeOffset: Double(idx) * step))
                searchLocation = range.location + range.length
            }
        }

        return SynthesizedAudio(samples: samples, sampleRate: sr, wordMarkers: markers)
    }
}
