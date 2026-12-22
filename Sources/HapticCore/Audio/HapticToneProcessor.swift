import Darwin
import Foundation

/// A single timed segment in a haptic tone pattern (constant pitch, exponential sweep, or silence/rest).
public struct ToneSegment: Equatable, Sendable {
    public let startHz: Double
    public let endHz: Double
    public let durationSeconds: Double
    public let level: Float
    public let isRest: Bool

    public init(hz: Double, durationSeconds: Double, level: Float = 1.0) {
        self.startHz = hz
        self.endHz = hz
        self.durationSeconds = max(0.01, durationSeconds)
        self.level = min(1.0, max(0.0, level))
        self.isRest = false
    }

    public init(sweepFrom startHz: Double, to endHz: Double, durationSeconds: Double, level: Float = 1.0) {
        self.startHz = startHz
        self.endHz = endHz
        self.durationSeconds = max(0.02, durationSeconds)
        self.level = min(1.0, max(0.0, level))
        self.isRest = false
    }

    public static func rest(durationSeconds: Double) -> ToneSegment {
        ToneSegment(restDuration: max(0.01, durationSeconds))
    }

    private init(restDuration: Double) {
        self.startHz = 0
        self.endHz = 0
        self.durationSeconds = restDuration
        self.level = 0
        self.isRest = true
    }
}

/// Real-time telemetry emitted during tone or music playback.
public struct ToneTelemetry: Equatable, Sendable {
    public let elapsedSeconds: Double
    public let totalSeconds: Double
    public let frequencyHz: Double
    public let level: Float
    public let segmentIndex: Int

    public static let idle = ToneTelemetry(
        elapsedSeconds: 0,
        totalSeconds: 0,
        frequencyHz: 0,
        level: 0,
        segmentIndex: -1
    )
}

/// Translates tone segments, frequency sweeps, and musical notes into phase-aligned
/// Force Touch trackpad motor actuations using the shared `HapticEngine`.
///
/// Safety & hardware invariants:
/// - Frequency is clamped to the Force Touch trackpad's clean audible range (`98 Hz – 4,000 Hz`).
/// - Overall intensity is strictly clamped to `<= 1.0` (normal rated maximum).
/// - Each sine burst spans an integer number of full cycles (~20–30 ms) to minimize phase clicks.
public final class HapticToneProcessor: @unchecked Sendable {
    public static let minFrequencyHz: Double = 98.0
    public static let maxFrequencyHz: Double = 4000.0

    private let engine: HapticEngine
    private let ticksPerSecond: Double
    private let useRealTimeClock: Bool

    public init(engine: HapticEngine, useRealTimeClock: Bool = true) {
        self.engine = engine
        self.useRealTimeClock = useRealTimeClock
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        self.ticksPerSecond = 1e9 * Double(timebase.denom) / Double(max(1, timebase.numer))
    }

    /// Plays a sequence of `ToneSegment`s synchronously on the calling background thread.
    /// Returns `true` if the pattern finished naturally, or `false` if interrupted.
    @discardableResult
    public func playSegments(
        _ segments: [ToneSegment],
        masterIntensity: Float,
        preferExternal: Bool,
        onTelemetry: ((ToneTelemetry) -> Void)? = nil
    ) throws -> Bool {
        guard !segments.isEmpty else { return true }

        _ = try engine.ensureOpen(preferExternal: preferExternal)
        if useRealTimeClock {
            pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        }

        let safeMaster = min(Float(1.0), max(Float(0.05), masterIntensity))
        let totalDuration = segments.reduce(0.0) { $0 + $1.durationSeconds }
        let startTicks = mach_absolute_time()
        var elapsed = 0.0

        for (segIdx, seg) in segments.enumerated() {
            if engine.isStopRequested {
                onTelemetry?(.idle)
                return false
            }

            let segStart = elapsed
            let segEnd = segStart + seg.durationSeconds

            if seg.isRest || seg.level <= 0.001 {
                onTelemetry?(ToneTelemetry(
                    elapsedSeconds: elapsed,
                    totalSeconds: totalDuration,
                    frequencyHz: 0,
                    level: 0,
                    segmentIndex: segIdx
                ))
                elapsed = segEnd
                if useRealTimeClock {
                    waitUntil(startTicks &+ UInt64(elapsed * ticksPerSecond))
                }
                continue
            }

            let clampedStart = min(Self.maxFrequencyHz, max(Self.minFrequencyHz, seg.startHz))
            let clampedEnd = min(Self.maxFrequencyHz, max(Self.minFrequencyHz, seg.endHz))
            let isSweep = abs(clampedEnd - clampedStart) > 0.5

            var localT = 0.0
            while localT < seg.durationSeconds {
                if engine.isStopRequested {
                    onTelemetry?(.idle)
                    return false
                }

                let frac = min(1.0, localT / max(0.001, seg.durationSeconds))
                let hz = isSweep
                    ? clampedStart * pow(clampedEnd / clampedStart, frac)
                    : clampedStart

                // Soft 12 ms attack and 16 ms release envelope for clean musical articulation
                var env: Double = 1.0
                if localT < 0.012 {
                    env = 0.4 + 0.6 * (localT / 0.012)
                }
                let remaining = seg.durationSeconds - localT
                if remaining < 0.016 && seg.durationSeconds > 0.04 {
                    env *= max(0.25, remaining / 0.016)
                }

                let targetChunk = isSweep ? 0.018 : 0.028
                let cycleAligned = max(1.0, (targetChunk * hz).rounded()) / hz
                let step = min(cycleAligned, max(0.004, remaining))
                let level = min(Float(1.0), Float(Double(seg.level * safeMaster) * env))

                try engine.actuator.play(
                    tones: [HapticTone(frequencyHz: hz, amplitude: 1.0)],
                    durationMs: step * 1000.0,
                    level: level
                )

                onTelemetry?(ToneTelemetry(
                    elapsedSeconds: segStart + localT,
                    totalSeconds: totalDuration,
                    frequencyHz: hz,
                    level: level,
                    segmentIndex: segIdx
                ))

                localT += step
                elapsed = segStart + localT
                if useRealTimeClock {
                    waitUntil(startTicks &+ UInt64(elapsed * ticksPerSecond))
                }
            }
        }

        if !engine.isStopRequested {
            onTelemetry?(ToneTelemetry(
                elapsedSeconds: totalDuration,
                totalSeconds: totalDuration,
                frequencyHz: 0,
                level: 0,
                segmentIndex: segments.count
            ))
        }
        return !engine.isStopRequested
    }

    private func waitUntil(_ targetTicks: UInt64) {
        let spinMargin = UInt64(0.0015 * ticksPerSecond)
        while !engine.isStopRequested {
            let now = mach_absolute_time()
            if now >= targetTicks { return }
            let remaining = targetTicks - now
            if remaining > spinMargin {
                let sleepMicros = UInt32(Double(remaining - spinMargin) / ticksPerSecond * 1_000_000.0)
                if sleepMicros > 0 {
                    usleep(min(sleepMicros, 15_000))
                }
            }
        }
    }
}
