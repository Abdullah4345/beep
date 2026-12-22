import Foundation

/// Active haptic usage category tracked by the Hardware Safety Engine.
public enum HapticUsageMode: String, CaseIterable, Codable, Sendable {
    case speech
    case tones
    case music

    public var displayName: String {
        switch self {
        case .speech: return "Speech"
        case .tones: return "Tones"
        case .music: return "Music"
        }
    }
}

/// Persisted configuration for VIXI's Hardware Safety Engine.
///
/// Rationale for conservative defaults:
/// - `maxMotorIntensity = 1.0`: Matches the normal rated maximum strength established by NO SPEAKER;
///   higher values are never permitted because the driver stalls and hardware stress increases.
/// - `maxContinuousPlaybackSeconds = 45.0`: Conservative continuous oscillation cap allowing normal
///   paragraphs and melodies while ensuring periodic rest intervals. This is a precautionary limit
///   and does not guarantee hardware longevity.
/// - `cooldownDurationSeconds = 10.0`: Brief mandatory rest period after hitting the continuous limit.
public struct SafetyConfiguration: Equatable, Codable, Sendable {
    public static let absoluteMaxIntensity: Double = 1.0
    public static let minConfigurableIntensity: Double = 0.20
    public static let minContinuousSeconds: Double = 15.0
    public static let maxContinuousSeconds: Double = 90.0
    public static let minCooldownSeconds: Double = 5.0
    public static let maxCooldownSeconds: Double = 30.0

    public var isProtectionEnabled: Bool
    public var maxContinuousPlaybackSeconds: Double
    public var automaticCooldownEnabled: Bool
    public var cooldownDurationSeconds: Double
    public var maxMotorIntensity: Double

    public init(
        isProtectionEnabled: Bool = true,
        maxContinuousPlaybackSeconds: Double = 45.0,
        automaticCooldownEnabled: Bool = true,
        cooldownDurationSeconds: Double = 10.0,
        maxMotorIntensity: Double = 1.0
    ) {
        self.isProtectionEnabled = isProtectionEnabled
        self.maxContinuousPlaybackSeconds = min(Self.maxContinuousSeconds, max(Self.minContinuousSeconds, maxContinuousPlaybackSeconds))
        self.automaticCooldownEnabled = automaticCooldownEnabled
        self.cooldownDurationSeconds = min(Self.maxCooldownSeconds, max(Self.minCooldownSeconds, cooldownDurationSeconds))
        self.maxMotorIntensity = min(Self.absoluteMaxIntensity, max(Self.minConfigurableIntensity, maxMotorIntensity))
    }

    public func clamped() -> SafetyConfiguration {
        SafetyConfiguration(
            isProtectionEnabled: isProtectionEnabled,
            maxContinuousPlaybackSeconds: maxContinuousPlaybackSeconds,
            automaticCooldownEnabled: automaticCooldownEnabled,
            cooldownDurationSeconds: cooldownDurationSeconds,
            maxMotorIntensity: maxMotorIntensity
        )
    }
}

/// Current operational state of the Hardware Safety Engine.
public enum SafetyEngineStatus: Equatable, Sendable {
    case ready
    case active(mode: HapticUsageMode)
    case cooldown(remainingSeconds: Double)
    case emergencyStopped
    case hardwareLocked(reason: String)

    public var summaryLabel: String {
        switch self {
        case .ready:
            return "Ready"
        case .active(let mode):
            return "Active (\(mode.displayName))"
        case .cooldown(let remaining):
            return "Cooldown (\(Int(ceil(remaining)))s)"
        case .emergencyStopped:
            return "Stopped"
        case .hardwareLocked:
            return "Hardware Locked"
        }
    }

    public var isBlocked: Bool {
        switch self {
        case .cooldown, .hardwareLocked:
            return true
        case .ready, .active, .emergencyStopped:
            return false
        }
    }
}

/// Recorded safety or hardware health event for diagnostics history.
public struct SafetyEvent: Identifiable, Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case cooldownTriggered
        case cooldownCompleted
        case emergencyStop
        case commandRejected
        case hardwareError
        case hardwareRevalidated
        case continuousLimitReached
    }

    public let id: UUID
    public let timestamp: Date
    public let kind: Kind
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), kind: Kind, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.message = message
    }
}

/// Errors thrown by the Hardware Safety Engine when a haptic command is blocked or invalid.
public enum SafetyError: LocalizedError, Equatable, Sendable {
    case excessiveIntensity(requested: Float, maxAllowed: Float)
    case invalidCommand(reason: String)
    case cooldownActive(remainingSeconds: Double)
    case continuousLimitReached(cooldownSeconds: Double)
    case hardwareLocked(reason: String)
    case emergencyStopActive

    public var errorDescription: String? {
        switch self {
        case .excessiveIntensity(let requested, let maxAllowed):
            return String(format: "Blocked haptic command: intensity %.0f%% exceeds safe limit (%.0f%%).", requested * 100, maxAllowed * 100)
        case .invalidCommand(let reason):
            return "Blocked invalid haptic command: \(reason)"
        case .cooldownActive(let remaining):
            return "Trackpad cooling down — ready in \(Int(ceil(max(1, remaining))))s."
        case .continuousLimitReached(let cooldown):
            return "Continuous playback limit reached. Trackpad resting for \(Int(cooldown.rounded()))s."
        case .hardwareLocked(let reason):
            return "Trackpad safety lock active: \(reason). Reinitialize hardware in Settings → Hardware Safety."
        case .emergencyStopActive:
            return "Playback halted by emergency stop."
        }
    }
}
