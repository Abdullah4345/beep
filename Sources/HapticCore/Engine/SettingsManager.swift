import Combine
import Foundation

public enum AppAppearance: String, CaseIterable, Identifiable, Codable, Sendable {
    case dark
    case light
    case system

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "System"
        }
    }
}

public enum DefaultInterfaceState: String, CaseIterable, Identifiable, Codable, Sendable {
    case compact
    case expanded

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compact: return "Compact Pill"
        case .expanded: return "Expanded Workspace"
        }
    }
}

public enum InterfaceTransparency: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard
    case reduced

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard: return "Liquid Glass"
        case .reduced: return "Higher Contrast"
        }
    }
}

public enum InterfaceScale: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard
    case comfortable

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard: return "Standard"
        case .comfortable: return "Comfortable"
        }
    }

    public var fontMultiplier: Double {
        switch self {
        case .standard: return 1.0
        case .comfortable: return 1.10
        }
    }
}

/// Persists all VIXI user preferences across launches via `UserDefaults`.
@MainActor
public final class SettingsManager: ObservableObject {
    private enum Keys {
        static let selectedVoiceIdentifier = "haptic.selectedVoiceIdentifier"
        static let playbackSpeed = "haptic.playbackSpeed"
        static let hapticIntensity = "haptic.hapticIntensity"
        static let processingProfile = "haptic.processingProfile"
        static let preferExternalTrackpad = "haptic.preferExternalTrackpad"
        static let appearance = "haptic.appearance"
        static let hasCompletedOnboarding = "haptic.hasCompletedOnboarding"
        static let showMenuBarIcon = "haptic.showMenuBarIcon"
        static let launchAtLogin = "haptic.launchAtLogin"
        static let defaultInterfaceState = "vixi.defaultInterfaceState"
        static let interfaceTransparency = "vixi.interfaceTransparency"
        static let reduceMotionOverride = "vixi.reduceMotionOverride"
        static let interfaceScale = "vixi.interfaceScale"
    }

    private let defaults: UserDefaults

    @Published public var selectedVoiceIdentifier: String? {
        didSet { defaults.set(selectedVoiceIdentifier, forKey: Keys.selectedVoiceIdentifier) }
    }

    @Published public var playbackSpeed: Double {
        didSet {
            let clamped = min(1.8, max(0.5, playbackSpeed))
            if clamped != playbackSpeed { playbackSpeed = clamped; return }
            defaults.set(clamped, forKey: Keys.playbackSpeed)
        }
    }

    /// Safe haptic output intensity (`0.2` to `1.0`, default `0.95`). Never exceeds `1.0`.
    @Published public var hapticIntensity: Double {
        didSet {
            let clamped = min(1.0, max(0.2, hapticIntensity))
            if clamped != hapticIntensity { hapticIntensity = clamped; return }
            defaults.set(clamped, forKey: Keys.hapticIntensity)
        }
    }

    @Published public var processingProfile: SpeechProcessingProfile {
        didSet { defaults.set(processingProfile.rawValue, forKey: Keys.processingProfile) }
    }

    @Published public var preferExternalTrackpad: Bool {
        didSet { defaults.set(preferExternalTrackpad, forKey: Keys.preferExternalTrackpad) }
    }

    @Published public var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    @Published public var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    @Published public var showMenuBarIcon: Bool {
        didSet { defaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon) }
    }

    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }

    @Published public var defaultInterfaceState: DefaultInterfaceState {
        didSet { defaults.set(defaultInterfaceState.rawValue, forKey: Keys.defaultInterfaceState) }
    }

    @Published public var interfaceTransparency: InterfaceTransparency {
        didSet { defaults.set(interfaceTransparency.rawValue, forKey: Keys.interfaceTransparency) }
    }

    @Published public var reduceMotionOverride: Bool {
        didSet { defaults.set(reduceMotionOverride, forKey: Keys.reduceMotionOverride) }
    }

    @Published public var interfaceScale: InterfaceScale {
        didSet { defaults.set(interfaceScale.rawValue, forKey: Keys.interfaceScale) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.selectedVoiceIdentifier = defaults.string(forKey: Keys.selectedVoiceIdentifier)

        let storedSpeed = defaults.object(forKey: Keys.playbackSpeed) as? Double ?? 1.0
        self.playbackSpeed = min(1.8, max(0.5, storedSpeed))

        let storedIntensity = defaults.object(forKey: Keys.hapticIntensity) as? Double ?? 0.95
        self.hapticIntensity = min(1.0, max(0.2, storedIntensity))

        if let rawProfile = defaults.string(forKey: Keys.processingProfile),
           let profile = SpeechProcessingProfile(rawValue: rawProfile) {
            self.processingProfile = profile
        } else {
            self.processingProfile = .balanced
        }

        self.preferExternalTrackpad = defaults.bool(forKey: Keys.preferExternalTrackpad)

        if let rawAppearance = defaults.string(forKey: Keys.appearance),
           let appAppearance = AppAppearance(rawValue: rawAppearance) {
            self.appearance = appAppearance
        } else {
            self.appearance = .dark
        }

        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        self.showMenuBarIcon = defaults.object(forKey: Keys.showMenuBarIcon) as? Bool ?? true
        self.launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)

        if let rawState = defaults.string(forKey: Keys.defaultInterfaceState),
           let state = DefaultInterfaceState(rawValue: rawState) {
            self.defaultInterfaceState = state
        } else {
            self.defaultInterfaceState = .compact
        }

        if let rawTrans = defaults.string(forKey: Keys.interfaceTransparency),
           let trans = InterfaceTransparency(rawValue: rawTrans) {
            self.interfaceTransparency = trans
        } else {
            self.interfaceTransparency = .standard
        }

        self.reduceMotionOverride = defaults.bool(forKey: Keys.reduceMotionOverride)

        if let rawScale = defaults.string(forKey: Keys.interfaceScale),
           let scale = InterfaceScale(rawValue: rawScale) {
            self.interfaceScale = scale
        } else {
            self.interfaceScale = .standard
        }
    }

    public func resetToDefaults() {
        selectedVoiceIdentifier = nil
        playbackSpeed = 1.0
        hapticIntensity = 0.95
        processingProfile = .balanced
        preferExternalTrackpad = false
        appearance = .dark
        showMenuBarIcon = true
        defaultInterfaceState = .compact
        interfaceTransparency = .standard
        reduceMotionOverride = false
        interfaceScale = .standard
    }
}
