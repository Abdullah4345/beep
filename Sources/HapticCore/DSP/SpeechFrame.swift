import Foundation

/// A single 10 ms frame of extracted speech acoustics for haptic motor synthesis.
public struct SpeechFrame: Equatable, Sendable {
    /// First three resonant formant frequencies (F1, F2, F3) in Hertz.
    public var formants: [Double]
    /// Relative spectral amplitudes at F1, F2, F3.
    public var amplitudes: [Double]
    /// Perceptually compressed loudness in `0.0...1.0`.
    public var level: Float
    /// True for voiced vowels/sonorants; false for unvoiced fricatives/plosives/silence.
    public var isVoiced: Bool
    /// Fundamental pitch frequency (F0) in Hertz (clamped to 70–250 Hz).
    public var fundamentalHz: Double

    public init(
        formants: [Double] = [500, 1500, 2500],
        amplitudes: [Double] = [1.0, 0.5, 0.25],
        level: Float = 0,
        isVoiced: Bool = false,
        fundamentalHz: Double = 110.0
    ) {
        self.formants = formants
        self.amplitudes = amplitudes
        self.level = level
        self.isVoiced = isVoiced
        self.fundamentalHz = fundamentalHz
    }
}

/// Output of `SpeechAnalyzer`: analyzed frames plus the leading silence trim duration so
/// word-timing markers remain synchronized with the trimmed playback timeline.
public struct AnalyzedSpeech: Equatable, Sendable {
    public let frames: [SpeechFrame]
    public let hopSeconds: Double
    public let leadingTrimSeconds: Double

    public var duration: Double {
        Double(frames.count) * hopSeconds
    }

    public init(frames: [SpeechFrame], hopSeconds: Double, leadingTrimSeconds: Double) {
        self.frames = frames
        self.hopSeconds = hopSeconds
        self.leadingTrimSeconds = leadingTrimSeconds
    }
}

/// Acoustic-to-haptic mapping profiles tailored for trackpad glass resonance.
public enum SpeechProcessingProfile: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Two-formant synthesis (F1 + boosted F2) — matches NO SPEAKER's blind-tested clarity/loudness sweet spot.
    case balanced
    /// Emphasizes F2 articulation and sharper consonant bursts for maximum intelligibility.
    case clarity
    /// Adds a subtle F3 shimmer and fuller F1 weight for warmer resonance on larger trackpads.
    case warm

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balanced: return "Balanced (2-Formant)"
        case .clarity: return "Crisp Clarity"
        case .warm: return "Warm Resonance"
        }
    }

    public var subtitle: String {
        switch self {
        case .balanced: return "Loudest, clearest F1 + F2 blend"
        case .clarity: return "Boosted F2 & crisp consonants"
        case .warm: return "Richer F1 with subtle F3 overtone"
        }
    }
}
