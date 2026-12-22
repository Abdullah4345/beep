import Darwin
import Foundation

/// Live telemetry emitted by `HapticEngine` during actuation to drive UI animations and diagnostics.
public struct HapticTelemetry: Equatable, Sendable {
    public let segmentTime: Double
    public let segmentDuration: Double
    public let fundamentalHz: Double
    public let formant1Hz: Double
    public let formant2Hz: Double
    public let level: Float
    public let isVoiced: Bool
    public let totalActuations: Int

    public static let idle = HapticTelemetry(
        segmentTime: 0,
        segmentDuration: 0,
        fundamentalHz: 0,
        formant1Hz: 0,
        formant2Hz: 0,
        level: 0,
        isVoiced: false,
        totalActuations: 0
    )

    public init(
        segmentTime: Double,
        segmentDuration: Double,
        fundamentalHz: Double,
        formant1Hz: Double,
        formant2Hz: Double,
        level: Float,
        isVoiced: Bool,
        totalActuations: Int
    ) {
        self.segmentTime = segmentTime
        self.segmentDuration = segmentDuration
        self.fundamentalHz = fundamentalHz
        self.formant1Hz = formant1Hz
        self.formant2Hz = formant2Hz
        self.level = level
        self.isVoiced = isVoiced
        self.totalActuations = totalActuations
    }
}

/// Drives a `TrackpadActuatorProtocol` in real time from analyzed `SpeechFrame`s.
///
/// Uses `mach_absolute_time` with a 1.5 ms spin margin so pitch-synchronous pulses stay
/// phase-tight without pegging a CPU core, while supporting immediate stop and clean pause/resume.
public final class HapticEngine: @unchecked Sendable {
    public let actuator: TrackpadActuatorProtocol

    private let stateLock = NSLock()
    private var _stopRequested = false
    private var _isPaused = false
    private var _intensity: Float = 1.0
    private var _profile: SpeechProcessingProfile = .balanced
    private var _totalActuations: Int = 0
    private let ticksPerSecond: Double
    private let useRealTimeClock: Bool

    public init(actuator: TrackpadActuatorProtocol, useRealTimeClock: Bool = true) {
        self.actuator = actuator
        self.useRealTimeClock = useRealTimeClock
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        self.ticksPerSecond = 1e9 * Double(timebase.denom) / Double(max(1, timebase.numer))
    }

    public var intensity: Float {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _intensity }
        set {
            stateLock.lock()
            _intensity = min(1.0, max(0.05, newValue))
            stateLock.unlock()
        }
    }

    public var profile: SpeechProcessingProfile {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _profile }
        set { stateLock.lock(); _profile = newValue; stateLock.unlock() }
    }

    public var isPaused: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return _isPaused
    }

    public var isStopRequested: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return _stopRequested
    }

    public var totalActuations: Int {
        stateLock.lock(); defer { stateLock.unlock() }
        return _totalActuations
    }

    public func prepareForPlayback() {
        stateLock.lock()
        _stopRequested = false
        _isPaused = false
        stateLock.unlock()
    }

    public func pause() {
        stateLock.lock()
        _isPaused = true
        stateLock.unlock()
    }

    public func resume() {
        stateLock.lock()
        _isPaused = false
        stateLock.unlock()
    }

    public func stop() {
        stateLock.lock()
        _stopRequested = true
        _isPaused = false
        stateLock.unlock()
    }

    public func resetActuationCounter() {
        stateLock.lock()
        _totalActuations = 0
        stateLock.unlock()
    }

    /// Ensures the trackpad actuator is open with the requested preference.
    @discardableResult
    public func ensureOpen(preferExternal: Bool) throws -> TrackpadDeviceInfo {
        if let active = actuator.activeDevice, actuator.isOpen, preferExternal == !active.isBuiltIn {
            return active
        }
        return try actuator.open(preferExternal: preferExternal)
    }

    public func closeHardware() {
        stop()
        actuator.close()
    }

    /// Plays an analyzed speech segment synchronously on the calling background thread.
    /// Returns `true` if the segment completed naturally, or `false` if stopped early.
    @discardableResult
    public func playSpeech(
        _ analyzed: AnalyzedSpeech,
        preferExternal: Bool,
        onTelemetry: ((HapticTelemetry) -> Void)? = nil
    ) throws -> Bool {
        guard !analyzed.frames.isEmpty else { return true }

        _ = try ensureOpen(preferExternal: preferExternal)

        if useRealTimeClock {
            pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        }

        let frames = analyzed.frames
        let hop = analyzed.hopSeconds
        let totalDuration = analyzed.duration

        var baseStartTicks = mach_absolute_time()
        var t = 0.0
        var lastTelemetryTime = -1.0

        while t < totalDuration {
            if isStopRequested {
                onTelemetry?(.idle)
                return false
            }

            if isPaused {
                let pauseStart = mach_absolute_time()
                onTelemetry?(HapticTelemetry(
                    segmentTime: t,
                    segmentDuration: totalDuration,
                    fundamentalHz: 0,
                    formant1Hz: 0,
                    formant2Hz: 0,
                    level: 0,
                    isVoiced: false,
                    totalActuations: totalActuations
                ))
                while isPaused && !isStopRequested {
                    usleep(10_000)
                }
                if isStopRequested {
                    onTelemetry?(.idle)
                    return false
                }
                let pausedTicks = mach_absolute_time() - pauseStart
                baseStartTicks &+= pausedTicks
            }

            let frameIndex = min(frames.count - 1, max(0, Int(t / hop)))
            let frame = frames[frameIndex]
            let currentIntensity = intensity
            let currentProfile = profile

            var step = 0.005
            var emittedLevel: Float = 0

            if frame.level > 0 {
                if frame.isVoiced {
                    step = 1.0 / max(70.0, frame.fundamentalHz)
                    let tones = SpeechAnalyzer.voicedTones(for: frame, profile: currentProfile)
                    // Strict safety cap: never exceed 1.0 motor strength.
                    let level = min(Float(1.0), frame.level * currentIntensity)
                    try actuator.play(tones: tones, durationMs: step * 1000.0, level: level)
                    emittedLevel = level
                    incrementActuations()
                } else {
                    step = 0.004
                    let tones = SpeechAnalyzer.consonantTones(profile: currentProfile)
                    let consonantGain: Float = (currentProfile == .clarity) ? 0.78 : 0.70
                    let level = min(Float(1.0), frame.level * consonantGain * currentIntensity)
                    try actuator.play(tones: tones, durationMs: step * 1000.0, level: level)
                    emittedLevel = level
                    incrementActuations()
                }
            }

            if t - lastTelemetryTime >= 0.025 || lastTelemetryTime < 0 {
                lastTelemetryTime = t
                onTelemetry?(HapticTelemetry(
                    segmentTime: t,
                    segmentDuration: totalDuration,
                    fundamentalHz: frame.isVoiced ? frame.fundamentalHz : 0,
                    formant1Hz: frame.level > 0 ? frame.formants[0] : 0,
                    formant2Hz: frame.level > 0 ? frame.formants[1] : 0,
                    level: emittedLevel,
                    isVoiced: frame.isVoiced,
                    totalActuations: totalActuations
                ))
            }

            t += step
            if useRealTimeClock {
                waitUntil(baseStartTicks &+ UInt64(t * ticksPerSecond))
            }
        }

        return !isStopRequested
    }

    /// Plays a brief, pleasant 3-note chime on the trackpad motor to verify hardware works.
    public func playTestChime(preferExternal: Bool) throws {
        prepareForPlayback()
        _ = try ensureOpen(preferExternal: preferExternal)

        let notes: [Double] = [880.0, 1108.73, 1318.51] // A5, C#6, E6 — clean trackpad resonance range
        let safeLevel = min(Float(0.85), max(Float(0.25), intensity * 0.85))
        for freq in notes where !isStopRequested {
            let seg = max(1.0, (0.075 * freq).rounded()) / freq
            try actuator.play(tones: [HapticTone(frequencyHz: freq, amplitude: 1.0)], durationMs: seg * 1000.0, level: safeLevel)
            incrementActuations()
            if useRealTimeClock {
                waitUntil(mach_absolute_time() &+ UInt64(seg * ticksPerSecond))
            }
        }
    }

    private func incrementActuations() {
        stateLock.lock()
        _totalActuations += 1
        stateLock.unlock()
    }

    private func waitUntil(_ targetTicks: UInt64) {
        let spinMargin = UInt64(0.0015 * ticksPerSecond)
        while !isStopRequested && !isPaused {
            let now = mach_absolute_time()
            if now >= targetTicks { return }
            let remaining = targetTicks - now
            if remaining > spinMargin {
                let sleepMicros = UInt32(Double(remaining - spinMargin) / ticksPerSecond * 1_000_000.0)
                if sleepMicros > 0 {
                    usleep(min(sleepMicros, 20_000))
                }
            }
        }
    }
}
