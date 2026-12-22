import Foundation

/// A single sinusoidal haptic tone sent to the trackpad motor.
public struct HapticTone: Equatable, Sendable {
    /// Frequency in Hertz (typically 98 Hz – 4,300 Hz).
    public let frequencyHz: Double
    /// Relative amplitude weight (automatically normalized so all simultaneous tones sum to 1.0).
    public let amplitude: Double

    public init(frequencyHz: Double, amplitude: Double) {
        self.frequencyHz = frequencyHz
        self.amplitude = amplitude
    }
}

/// Information about a discovered Force Touch trackpad actuator.
public struct TrackpadDeviceInfo: Equatable, Identifiable, Sendable {
    public let id: UInt64
    public let isBuiltIn: Bool
    public let hasActuator: Bool

    public var displayName: String {
        isBuiltIn ? "Built-in Force Touch Trackpad" : "External Magic Trackpad"
    }

    public init(id: UInt64, isBuiltIn: Bool, hasActuator: Bool) {
        self.id = id
        self.isBuiltIn = isBuiltIn
        self.hasActuator = hasActuator
    }
}

/// Errors produced when discovering, opening, or actuating the Force Touch haptic motor.
public enum HapticHardwareError: LocalizedError, Equatable, Sendable {
    case frameworkUnavailable
    case missingPrivateSymbols([String])
    case noTrackpadFound(isLaptop: Bool)
    case noForceTouchMotor
    case noExternalTrackpadFound
    case failedToOpenActuator(code: Int32)
    case actuatorNotOpen
    case actuationFailed(code: Int32)

    public var errorDescription: String? {
        switch self {
        case .frameworkUnavailable:
            return "macOS MultitouchSupport framework could not be loaded on this system."
        case .missingPrivateSymbols(let symbols):
            return "This macOS version is missing required trackpad haptic symbols (\(symbols.joined(separator: ", ")))."
        case .noTrackpadFound(let isLaptop):
            if isLaptop {
                return "No Force Touch trackpad was detected. Ensure your trackpad is active and try again."
            } else {
                return "No trackpad is connected. Connect a Magic Trackpad 2 or newer (Force Touch) to hear haptic speech."
            }
        case .noForceTouchMotor:
            return "A trackpad was detected, but it does not have a Force Touch haptic motor. Requires a 2015+ MacBook or Magic Trackpad 2+."
        case .noExternalTrackpadFound:
            return "External trackpad mode is enabled, but no external Force Touch Magic Trackpad was found."
        case .failedToOpenActuator(let code):
            return "Could not open the trackpad haptic actuator (status \(code))."
        case .actuatorNotOpen:
            return "Trackpad haptic actuator is not open."
        case .actuationFailed(let code):
            return "Trackpad actuation failed (status \(code))."
        }
    }
}

/// Abstraction over the physical Force Touch trackpad motor.
/// Isolates private MultitouchSupport calls behind a replaceable, mockable boundary.
public protocol TrackpadActuatorProtocol: AnyObject, Sendable {
    /// Whether the private framework and required symbols are present.
    var isFrameworkAvailable: Bool { get }
    /// Whether an actuator handle is currently open and ready to receive tones.
    var isOpen: Bool { get }
    /// Info about the currently opened trackpad device, if open.
    var activeDevice: TrackpadDeviceInfo? { get }

    /// Enumerates connected multitouch trackpads and checks whether each exposes a Force Touch actuator.
    func discoverDevices() throws -> [TrackpadDeviceInfo]

    /// Opens a Force Touch actuator. If `preferExternal` is true, only an external Magic Trackpad is opened.
    @discardableResult
    func open(preferExternal: Bool) throws -> TrackpadDeviceInfo

    /// Closes the currently opened actuator if open.
    func close()

    /// Plays one or more simultaneous sine tones on the haptic motor for `durationMs` milliseconds
    /// at overall `level` strictly clamped to `0.0...1.0` (never exceeding the normal motor maximum).
    func play(tones: [HapticTone], durationMs: Double, level: Float) throws
}

/// Thread-safe, hardware-independent mock actuator for unit tests and UI testing on Macs without Force Touch.
public final class MockTrackpadActuator: TrackpadActuatorProtocol, @unchecked Sendable {
    public struct RecordedActuation: Equatable, Sendable {
        public let tones: [HapticTone]
        public let durationMs: Double
        public let level: Float
    }

    private let lock = NSLock()
    private var _isOpen = false
    private var _activeDevice: TrackpadDeviceInfo?
    private var _recordedActuations: [RecordedActuation] = []

    public var simulatedDevices: [TrackpadDeviceInfo]
    public var simulatedError: HapticHardwareError?
    public var simulatedFrameworkAvailable: Bool

    public init(
        devices: [TrackpadDeviceInfo] = [TrackpadDeviceInfo(id: 1, isBuiltIn: true, hasActuator: true)],
        frameworkAvailable: Bool = true,
        error: HapticHardwareError? = nil
    ) {
        self.simulatedDevices = devices
        self.simulatedFrameworkAvailable = frameworkAvailable
        self.simulatedError = error
    }

    public var isFrameworkAvailable: Bool { simulatedFrameworkAvailable }

    public var isOpen: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isOpen
    }

    public var activeDevice: TrackpadDeviceInfo? {
        lock.lock(); defer { lock.unlock() }
        return _activeDevice
    }

    public var recordedActuations: [RecordedActuation] {
        lock.lock(); defer { lock.unlock() }
        return _recordedActuations
    }

    public func clearRecordings() {
        lock.lock(); defer { lock.unlock() }
        _recordedActuations.removeAll()
    }

    public func discoverDevices() throws -> [TrackpadDeviceInfo] {
        if let err = simulatedError { throw err }
        guard simulatedFrameworkAvailable else { throw HapticHardwareError.frameworkUnavailable }
        return simulatedDevices
    }

    @discardableResult
    public func open(preferExternal: Bool) throws -> TrackpadDeviceInfo {
        if let err = simulatedError { throw err }
        guard simulatedFrameworkAvailable else { throw HapticHardwareError.frameworkUnavailable }
        let candidates = preferExternal
            ? simulatedDevices.filter { !$0.isBuiltIn && $0.hasActuator }
            : simulatedDevices.filter { $0.hasActuator }.sorted { $0.isBuiltIn && !$1.isBuiltIn }
        guard let dev = candidates.first else {
            if preferExternal { throw HapticHardwareError.noExternalTrackpadFound }
            throw simulatedDevices.isEmpty
                ? HapticHardwareError.noTrackpadFound(isLaptop: true)
                : HapticHardwareError.noForceTouchMotor
        }
        lock.lock()
        _isOpen = true
        _activeDevice = dev
        lock.unlock()
        return dev
    }

    public func close() {
        lock.lock()
        _isOpen = false
        _activeDevice = nil
        lock.unlock()
    }

    public func play(tones: [HapticTone], durationMs: Double, level: Float) throws {
        lock.lock()
        defer { lock.unlock() }
        if let err = simulatedError { throw err }
        guard _isOpen else { throw HapticHardwareError.actuatorNotOpen }
        guard !tones.isEmpty, durationMs > 0 else { return }
        let clampedLevel = min(1.0, max(0.0, level))
        _recordedActuations.append(RecordedActuation(tones: tones, durationMs: durationMs, level: clampedLevel))
    }
}
