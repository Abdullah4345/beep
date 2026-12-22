import Foundation

/// Validates every outgoing haptic motor command before it can reach the physical trackpad.
public struct HapticCommandValidator: Sendable {
    public static let minFrequencyHz: Double = 50.0
    public static let maxFrequencyHz: Double = 4500.0
    public static let minDurationMs: Double = 0.5
    public static let maxDurationMs: Double = 5000.0
    /// Absolute ceiling matching NO SPEAKER's normal rated maximum motor strength.
    public static let absoluteMaxLevel: Float = 1.0

    public init() {}

    /// Validates tones, duration, and intensity. Throws `SafetyError` if invalid or excessive.
    public func validate(
        tones: [HapticTone],
        durationMs: Double,
        level: Float,
        configuredMaxIntensity: Float
    ) throws -> (tones: [HapticTone], durationMs: Double, level: Float) {
        guard !tones.isEmpty else {
            throw SafetyError.invalidCommand(reason: "Empty tone list")
        }
        guard durationMs.isFinite, durationMs >= Self.minDurationMs, durationMs <= Self.maxDurationMs else {
            throw SafetyError.invalidCommand(reason: "Duration \(durationMs) ms outside safe range")
        }
        guard level.isFinite, level >= 0.0 else {
            throw SafetyError.invalidCommand(reason: "Invalid motor level \(level)")
        }

        let effectiveMax = min(Self.absoluteMaxLevel, max(0.05, configuredMaxIntensity))
        // Reject commands explicitly requesting intensity above the absolute physical ceiling (> 1.0)
        if level > Self.absoluteMaxLevel + 0.001 {
            throw SafetyError.excessiveIntensity(requested: level, maxAllowed: Self.absoluteMaxLevel)
        }

        var validatedTones: [HapticTone] = []
        validatedTones.reserveCapacity(tones.count)
        for tone in tones {
            guard tone.frequencyHz.isFinite,
                  tone.frequencyHz >= Self.minFrequencyHz,
                  tone.frequencyHz <= Self.maxFrequencyHz else {
                throw SafetyError.invalidCommand(reason: "Frequency \(tone.frequencyHz) Hz outside supported range")
            }
            guard tone.amplitude.isFinite, tone.amplitude >= 0.0 else {
                throw SafetyError.invalidCommand(reason: "Invalid tone amplitude \(tone.amplitude)")
            }
            validatedTones.append(tone)
        }

        // Enforce MotorIntensityLimiter: cap effective output level to configured safe limit.
        let limitedLevel = MotorIntensityLimiter.limit(level: level, maxAllowed: effectiveMax)
        return (validatedTones, durationMs, limitedLevel)
    }
}

/// Strictly enforces the motor intensity ceiling across all modes.
public enum MotorIntensityLimiter {
    public static func limit(level: Float, maxAllowed: Float) -> Float {
        let safeMax = min(HapticCommandValidator.absoluteMaxLevel, max(0.05, maxAllowed))
        return min(safeMax, max(0.0, level))
    }
}
