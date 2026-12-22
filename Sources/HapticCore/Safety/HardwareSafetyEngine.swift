import Combine
import Foundation

/// Central Hardware Safety Engine sitting strictly between all playback engines
/// (Speech, Tones, Music) and the low-level `TrackpadActuatorProtocol`.
///
/// Because `HardwareSafetyEngine` itself conforms to `TrackpadActuatorProtocol`,
/// no playback engine can bypass command validation, intensity limiting, continuous
/// duration protection, automatic cooldown, emergency stop, or hardware health locks.
public final class HardwareSafetyEngine: TrackpadActuatorProtocol, @unchecked Sendable {
    private static let configStorageKey = "vixi.safety.configuration"
    private static let maxEventHistory = 30

    public let underlyingActuator: TrackpadActuatorProtocol
    public let usageMonitor: UsageMonitor
    private let validator = HapticCommandValidator()
    private let defaults: UserDefaults
    private let clock: @Sendable () -> Date

    private let lock = NSLock()
    private var _configuration: SafetyConfiguration
    private var _activeMode: HapticUsageMode = .speech
    private var _isSessionActive: Bool = false
    private var _continuousActiveSeconds: Double = 0
    private var _lastActivityEnd: Date? = nil
    private var _cooldownEndDate: Date? = nil
    private var _hardwareLockReason: String? = nil
    private var _emergencyStopTriggered: Bool = false
    private var _events: [SafetyEvent] = []
    private var _hardwareErrors: [SafetyEvent] = []

    /// Callback invoked on main actor whenever safety state changes (cooldown, lock, usage, events).
    public var onStateChanged: (@Sendable () -> Void)?
    /// Callback invoked on main actor when emergency stop or continuous limit requires all playback managers to halt.
    public var onForceStopAllPlayback: (@Sendable () -> Void)?

    public init(
        underlyingActuator: TrackpadActuatorProtocol,
        defaults: UserDefaults = .standard,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.underlyingActuator = underlyingActuator
        self.defaults = defaults
        self.usageMonitor = UsageMonitor(defaults: defaults)
        self.clock = clock

        if let data = defaults.data(forKey: Self.configStorageKey),
           let decoded = try? JSONDecoder().decode(SafetyConfiguration.self, from: data) {
            self._configuration = decoded.clamped()
        } else {
            self._configuration = SafetyConfiguration()
        }
    }

    // MARK: - Configuration & State Inspection

    public var configuration: SafetyConfiguration {
        get { lock.lock(); defer { lock.unlock() }; return _configuration }
        set {
            let clamped = newValue.clamped()
            lock.lock()
            _configuration = clamped
            if !clamped.isProtectionEnabled {
                _cooldownEndDate = nil
            }
            if let data = try? JSONEncoder().encode(clamped) {
                defaults.set(data, forKey: Self.configStorageKey)
            }
            lock.unlock()
            notifyStateChanged()
        }
    }

    public var status: SafetyEngineStatus {
        lock.lock(); defer { lock.unlock() }
        return currentStatusLocked(now: clock())
    }

    public var cooldownRemainingSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        return cooldownRemainingLocked(now: clock())
    }

    public var continuousActiveSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        refreshRestDecayLocked(now: clock())
        return _continuousActiveSeconds
    }

    public var recentEvents: [SafetyEvent] {
        lock.lock(); defer { lock.unlock() }
        return _events
    }

    public var recentHardwareErrors: [SafetyEvent] {
        lock.lock(); defer { lock.unlock() }
        return _hardwareErrors
    }

    public var hardwareLockReason: String? {
        lock.lock(); defer { lock.unlock() }
        return _hardwareLockReason
    }

    // MARK: - Session Lifecycle (Called by Speech, Tones, and Music Managers)

    /// Marks the active mode for usage tracking and clears a previous emergency stop flag
    /// so a deliberate new user-initiated playback session can begin (if not in cooldown or hardware-locked).
    public func beginSession(mode: HapticUsageMode) throws {
        let now = clock()
        lock.lock()
        refreshRestDecayLocked(now: now)

        if let reason = _hardwareLockReason {
            lock.unlock()
            throw SafetyError.hardwareLocked(reason: reason)
        }
        if _configuration.isProtectionEnabled {
            let rem = cooldownRemainingLocked(now: now)
            if rem > 0 {
                lock.unlock()
                throw SafetyError.cooldownActive(remainingSeconds: rem)
            }
        }

        _emergencyStopTriggered = false
        _activeMode = mode
        _isSessionActive = true
        lock.unlock()

        usageMonitor.recordSessionStarted()
        notifyStateChanged()
    }

    public func endSession() {
        let now = clock()
        lock.lock()
        if _isSessionActive {
            _isSessionActive = false
            _lastActivityEnd = now
        }
        lock.unlock()
        usageMonitor.recordSessionEnded()
        notifyStateChanged()
    }

    // MARK: - Emergency Stop & Hardware Revalidation

    /// Immediately halts all haptic output, closes the underlying actuator, and notifies all playback engines.
    public func triggerEmergencyStop() {
        let now = clock()
        lock.lock()
        _emergencyStopTriggered = true
        _isSessionActive = false
        _lastActivityEnd = now
        recordEventLocked(SafetyEvent(timestamp: now, kind: .emergencyStop, message: "Emergency stop triggered — all haptic output halted."))
        lock.unlock()

        underlyingActuator.close()
        usageMonitor.recordSessionEnded()
        onForceStopAllPlayback?()
        notifyStateChanged()
    }

    /// Attempts to reinitialize and revalidate the Force Touch trackpad hardware after an error lock.
    @discardableResult
    public func revalidateHardware(preferExternal: Bool = false) -> Result<TrackpadDeviceInfo, Error> {
        let now = clock()
        underlyingActuator.close()
        do {
            let device = try underlyingActuator.open(preferExternal: preferExternal)
            underlyingActuator.close()
            lock.lock()
            _hardwareLockReason = nil
            _emergencyStopTriggered = false
            recordEventLocked(SafetyEvent(timestamp: now, kind: .hardwareRevalidated, message: "Trackpad revalidated: \(device.displayName)."))
            lock.unlock()
            notifyStateChanged()
            return .success(device)
        } catch {
            lock.lock()
            _hardwareLockReason = error.localizedDescription
            recordHardwareErrorLocked(SafetyEvent(timestamp: now, kind: .hardwareError, message: "Revalidation failed: \(error.localizedDescription)"))
            lock.unlock()
            usageMonitor.recordHardwareError()
            notifyStateChanged()
            return .failure(error)
        }
    }

    public func resetUsageStatistics() {
        usageMonitor.reset()
        notifyStateChanged()
    }

    public func clearEventHistory() {
        lock.lock()
        _events.removeAll()
        _hardwareErrors.removeAll()
        lock.unlock()
        notifyStateChanged()
    }

    // MARK: - TrackpadActuatorProtocol (Mandatory Safety Gate)

    public var isFrameworkAvailable: Bool {
        underlyingActuator.isFrameworkAvailable
    }

    public var isOpen: Bool {
        underlyingActuator.isOpen
    }

    public var activeDevice: TrackpadDeviceInfo? {
        underlyingActuator.activeDevice
    }

    public func discoverDevices() throws -> [TrackpadDeviceInfo] {
        try underlyingActuator.discoverDevices()
    }

    @discardableResult
    public func open(preferExternal: Bool) throws -> TrackpadDeviceInfo {
        let now = clock()
        lock.lock()
        refreshRestDecayLocked(now: now)

        if let reason = _hardwareLockReason {
            lock.unlock()
            throw SafetyError.hardwareLocked(reason: reason)
        }
        if _emergencyStopTriggered {
            lock.unlock()
            throw SafetyError.emergencyStopActive
        }
        if _configuration.isProtectionEnabled {
            let rem = cooldownRemainingLocked(now: now)
            if rem > 0 {
                lock.unlock()
                throw SafetyError.cooldownActive(remainingSeconds: rem)
            }
        }
        lock.unlock()

        do {
            let device = try underlyingActuator.open(preferExternal: preferExternal)
            return device
        } catch {
            lockHardware(reason: error.localizedDescription, now: now)
            throw error
        }
    }

    public func close() {
        underlyingActuator.close()
        let now = clock()
        lock.lock()
        if _isSessionActive {
            _isSessionActive = false
            _lastActivityEnd = now
        }
        lock.unlock()
        usageMonitor.recordSessionEnded()
        notifyStateChanged()
    }

    /// Validates, limits, accounts for continuous duration/cooldown, and forwards safe commands to hardware.
    public func play(tones: [HapticTone], durationMs: Double, level: Float) throws {
        let now = clock()
        lock.lock()
        refreshRestDecayLocked(now: now)

        if let reason = _hardwareLockReason {
            lock.unlock()
            throw SafetyError.hardwareLocked(reason: reason)
        }
        if _emergencyStopTriggered {
            lock.unlock()
            throw SafetyError.emergencyStopActive
        }

        let config = _configuration
        let mode = _activeMode

        if config.isProtectionEnabled {
            let rem = cooldownRemainingLocked(now: now)
            if rem > 0 {
                lock.unlock()
                throw SafetyError.cooldownActive(remainingSeconds: rem)
            }
        }
        lock.unlock()

        // 1. Validate command & enforce MotorIntensityLimiter
        let validated: (tones: [HapticTone], durationMs: Double, level: Float)
        do {
            validated = try validator.validate(
                tones: tones,
                durationMs: durationMs,
                level: level,
                configuredMaxIntensity: Float(config.maxMotorIntensity)
            )
        } catch {
            lock.lock()
            recordEventLocked(SafetyEvent(timestamp: now, kind: .commandRejected, message: error.localizedDescription))
            lock.unlock()
            notifyStateChanged()
            throw error
        }

        // 2. Check continuous playback duration limit BEFORE sending actuation
        let addedSeconds = validated.durationMs / 1000.0
        var triggeredLimit = false
        var cooldownSeconds = 0.0

        lock.lock()
        _continuousActiveSeconds += addedSeconds
        _lastActivityEnd = now

        if config.isProtectionEnabled && _continuousActiveSeconds >= config.maxContinuousPlaybackSeconds {
            triggeredLimit = true
            _isSessionActive = false
            recordEventLocked(SafetyEvent(
                timestamp: now,
                kind: .continuousLimitReached,
                message: "Reached \(Int(config.maxContinuousPlaybackSeconds))s continuous playback limit."
            ))
            if config.automaticCooldownEnabled {
                cooldownSeconds = config.cooldownDurationSeconds
                _cooldownEndDate = now.addingTimeInterval(cooldownSeconds)
                recordEventLocked(SafetyEvent(
                    timestamp: now,
                    kind: .cooldownTriggered,
                    message: "Automatic \(Int(cooldownSeconds))s cooldown started."
                ))
            } else {
                _continuousActiveSeconds = 0
            }
        }
        lock.unlock()

        if triggeredLimit {
            underlyingActuator.close()
            if cooldownSeconds > 0 {
                usageMonitor.recordCooldownEvent()
            }
            usageMonitor.recordSessionEnded()
            onForceStopAllPlayback?()
            notifyStateChanged()
            throw SafetyError.continuousLimitReached(cooldownSeconds: cooldownSeconds)
        }

        // 3. Forward validated, intensity-limited command to physical hardware
        do {
            try underlyingActuator.play(
                tones: validated.tones,
                durationMs: validated.durationMs,
                level: validated.level
            )
            usageMonitor.recordActiveDuration(addedSeconds, mode: mode)
        } catch {
            lockHardware(reason: error.localizedDescription, now: now)
            throw error
        }
    }

    // MARK: - Internal Helpers

    private func lockHardware(reason: String, now: Date) {
        underlyingActuator.close()
        lock.lock()
        _hardwareLockReason = reason
        _isSessionActive = false
        recordHardwareErrorLocked(SafetyEvent(timestamp: now, kind: .hardwareError, message: reason))
        lock.unlock()
        usageMonitor.recordHardwareError()
        onForceStopAllPlayback?()
        notifyStateChanged()
    }

    private func cooldownRemainingLocked(now: Date) -> Double {
        guard let end = _cooldownEndDate else { return 0 }
        let rem = end.timeIntervalSince(now)
        if rem <= 0 {
            _cooldownEndDate = nil
            _continuousActiveSeconds = 0
            recordEventLocked(SafetyEvent(timestamp: now, kind: .cooldownCompleted, message: "Cooldown completed — trackpad ready."))
            return 0
        }
        return rem
    }

    /// Naturally decays continuous active duration only if the trackpad has genuinely rested
    /// for at least the configured cooldown duration (switching modes immediately does NOT decay it).
    private func refreshRestDecayLocked(now: Date) {
        guard !_isSessionActive, let lastEnd = _lastActivityEnd, _cooldownEndDate == nil else { return }
        let rested = now.timeIntervalSince(lastEnd)
        if rested >= _configuration.cooldownDurationSeconds {
            _continuousActiveSeconds = 0
            _lastActivityEnd = nil
        }
    }

    private func currentStatusLocked(now: Date) -> SafetyEngineStatus {
        if let reason = _hardwareLockReason {
            return .hardwareLocked(reason: reason)
        }
        if _configuration.isProtectionEnabled {
            let rem = cooldownRemainingLocked(now: now)
            if rem > 0 {
                return .cooldown(remainingSeconds: rem)
            }
        }
        if _isSessionActive {
            return .active(mode: _activeMode)
        }
        if _emergencyStopTriggered {
            return .emergencyStopped
        }
        return .ready
    }

    private func recordEventLocked(_ event: SafetyEvent) {
        _events.insert(event, at: 0)
        if _events.count > Self.maxEventHistory {
            _events.removeLast(_events.count - Self.maxEventHistory)
        }
    }

    private func recordHardwareErrorLocked(_ event: SafetyEvent) {
        _hardwareErrors.insert(event, at: 0)
        if _hardwareErrors.count > Self.maxEventHistory {
            _hardwareErrors.removeLast(_hardwareErrors.count - Self.maxEventHistory)
        }
        recordEventLocked(event)
    }

    private func notifyStateChanged() {
        onStateChanged?()
    }
}

/// Lightweight `@MainActor ObservableObject` view-model bridging `HardwareSafetyEngine`
/// into VIXI's Settings view and subtle cooldown notices without background idle polling.
@MainActor
public final class SafetyStateObserver: ObservableObject {
    @Published public var configuration: SafetyConfiguration {
        didSet {
            if configuration != engine.configuration {
                engine.configuration = configuration
            }
        }
    }
    @Published public private(set) var status: SafetyEngineStatus = .ready
    @Published public private(set) var usage: UsageStatistics = .empty
    @Published public private(set) var cooldownRemainingSeconds: Double = 0
    @Published public private(set) var continuousActiveSeconds: Double = 0
    @Published public private(set) var recentEvents: [SafetyEvent] = []
    @Published public private(set) var recentHardwareErrors: [SafetyEvent] = []

    public let engine: HardwareSafetyEngine
    private var cooldownTimer: Timer?

    public init(engine: HardwareSafetyEngine) {
        self.engine = engine
        self.configuration = engine.configuration
        refresh()

        engine.onStateChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    public func refresh() {
        status = engine.status
        usage = engine.usageMonitor.snapshot()
        cooldownRemainingSeconds = engine.cooldownRemainingSeconds
        continuousActiveSeconds = engine.continuousActiveSeconds
        recentEvents = engine.recentEvents
        recentHardwareErrors = engine.recentHardwareErrors
        updateCooldownTimerIfNeeded()
    }

    public func revalidateHardware(preferExternal: Bool) {
        _ = engine.revalidateHardware(preferExternal: preferExternal)
        refresh()
    }

    public func resetUsageStatistics() {
        engine.resetUsageStatistics()
        refresh()
    }

    public func clearHistory() {
        engine.clearEventHistory()
        refresh()
    }

    private func updateCooldownTimerIfNeeded() {
        if cooldownRemainingSeconds > 0 {
            if cooldownTimer == nil {
                cooldownTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.refresh()
                    }
                }
            }
        } else {
            cooldownTimer?.invalidate()
            cooldownTimer = nil
        }
    }
}
