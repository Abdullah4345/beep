import Foundation

/// Privacy-preserving local usage statistics (stores timing & counts only; never stores user text).
public struct UsageStatistics: Equatable, Codable, Sendable {
    public var totalPlaybackSeconds: Double
    public var currentSessionSeconds: Double
    public var totalSessions: Int
    public var speechSeconds: Double
    public var toneSeconds: Double
    public var musicSeconds: Double
    public var cooldownEvents: Int
    public var hardwareErrors: Int

    public static let empty = UsageStatistics(
        totalPlaybackSeconds: 0,
        currentSessionSeconds: 0,
        totalSessions: 0,
        speechSeconds: 0,
        toneSeconds: 0,
        musicSeconds: 0,
        cooldownEvents: 0,
        hardwareErrors: 0
    )

    public init(
        totalPlaybackSeconds: Double,
        currentSessionSeconds: Double,
        totalSessions: Int,
        speechSeconds: Double,
        toneSeconds: Double,
        musicSeconds: Double,
        cooldownEvents: Int,
        hardwareErrors: Int
    ) {
        self.totalPlaybackSeconds = totalPlaybackSeconds
        self.currentSessionSeconds = currentSessionSeconds
        self.totalSessions = totalSessions
        self.speechSeconds = speechSeconds
        self.toneSeconds = toneSeconds
        self.musicSeconds = musicSeconds
        self.cooldownEvents = cooldownEvents
        self.hardwareErrors = hardwareErrors
    }
}

/// Thread-safe local persistence layer for haptic usage statistics.
public final class UsageMonitor: @unchecked Sendable {
    private static let storageKey = "vixi.safety.usageStatistics"

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var stats: UsageStatistics
    private var lastPersistTime: TimeInterval = 0

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(UsageStatistics.self, from: data) {
            var restored = decoded
            restored.currentSessionSeconds = 0
            self.stats = restored
        } else {
            self.stats = .empty
        }
    }

    public func snapshot() -> UsageStatistics {
        lock.lock(); defer { lock.unlock() }
        return stats
    }

    public func recordSessionStarted() {
        lock.lock()
        stats.totalSessions += 1
        stats.currentSessionSeconds = 0
        persistLocked(force: true)
        lock.unlock()
    }

    public func recordActiveDuration(_ seconds: Double, mode: HapticUsageMode) {
        guard seconds > 0 && seconds.isFinite else { return }
        lock.lock()
        stats.totalPlaybackSeconds += seconds
        stats.currentSessionSeconds += seconds
        switch mode {
        case .speech: stats.speechSeconds += seconds
        case .tones: stats.toneSeconds += seconds
        case .music: stats.musicSeconds += seconds
        }
        persistLocked(force: false)
        lock.unlock()
    }

    public func recordSessionEnded() {
        lock.lock()
        persistLocked(force: true)
        lock.unlock()
    }

    public func recordCooldownEvent() {
        lock.lock()
        stats.cooldownEvents += 1
        persistLocked(force: true)
        lock.unlock()
    }

    public func recordHardwareError() {
        lock.lock()
        stats.hardwareErrors += 1
        persistLocked(force: true)
        lock.unlock()
    }

    public func reset() {
        lock.lock()
        stats = .empty
        persistLocked(force: true)
        lock.unlock()
    }

    private func persistLocked(force: Bool) {
        let now = Date().timeIntervalSinceReferenceDate
        guard force || (now - lastPersistTime) >= 2.0 else { return }
        lastPersistTime = now
        if let data = try? JSONEncoder().encode(stats) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
