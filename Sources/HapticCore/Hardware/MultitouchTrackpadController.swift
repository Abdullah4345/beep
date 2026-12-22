import Darwin
import Foundation
import IOKit

/// Low-level hardware controller wrapping Apple's private `MultitouchSupport.framework`.
///
/// All private API symbols are resolved dynamically via `dlopen` / `dlsym` at runtime so that:
/// - The binary never hard-links against private framework headers.
/// - Missing symbols on future/older macOS releases degrade gracefully with clear errors.
/// - Motor strength is strictly capped at normal maximum (`level <= 1.0`, normalized tone sum `== 1.0`).
public final class MultitouchTrackpadController: TrackpadActuatorProtocol, @unchecked Sendable {

    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias GetIDFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias IsBuiltInFn = @convention(c) (UnsafeMutableRawPointer) -> Bool
    private typealias ActuatorCreateFn = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias ActuatorOpenFn = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuatorCloseFn = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuationCreateFn = @convention(c) (CFDictionary, Int32) -> UnsafeMutableRawPointer?
    private typealias ActuationPlayFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, Float, Float) -> Int32

    private struct Symbols {
        let createList: CreateListFn?
        let getID: GetIDFn?
        let isBuiltIn: IsBuiltInFn?
        let actuatorCreate: ActuatorCreateFn?
        let actuatorOpen: ActuatorOpenFn?
        let actuatorClose: ActuatorCloseFn?
        let actuationCreate: ActuationCreateFn?
        let actuationPlay: ActuationPlayFn?

        var missingRequired: [String] {
            var missing: [String] = []
            if createList == nil { missing.append("MTDeviceCreateList") }
            if getID == nil { missing.append("MTDeviceGetDeviceID") }
            if actuatorCreate == nil { missing.append("MTActuatorCreateFromDeviceID") }
            if actuatorOpen == nil { missing.append("MTActuatorOpen") }
            if actuationCreate == nil { missing.append("MTActuationCreateFromDictionary") }
            if actuationPlay == nil { missing.append("MTActuationActuate") }
            return missing
        }
    }

    private let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    private let handle: UnsafeMutableRawPointer?
    private let symbols: Symbols
    private let lock = NSLock()

    private var motorRef: CFTypeRef?
    private var motorPointer: UnsafeMutableRawPointer?
    private var _activeDevice: TrackpadDeviceInfo?
    private var consecutiveFailures: Int = 0

    public init() {
        let h = dlopen(frameworkPath, RTLD_NOW)
        self.handle = h
        func resolve<T>(_ name: String, _: T.Type) -> T? {
            guard let h, let ptr = dlsym(h, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }
        self.symbols = Symbols(
            createList: resolve("MTDeviceCreateList", CreateListFn.self),
            getID: resolve("MTDeviceGetDeviceID", GetIDFn.self),
            isBuiltIn: resolve("MTDeviceIsBuiltIn", IsBuiltInFn.self),
            actuatorCreate: resolve("MTActuatorCreateFromDeviceID", ActuatorCreateFn.self),
            actuatorOpen: resolve("MTActuatorOpen", ActuatorOpenFn.self),
            actuatorClose: resolve("MTActuatorClose", ActuatorCloseFn.self),
            actuationCreate: resolve("MTActuationCreateFromDictionary", ActuationCreateFn.self),
            actuationPlay: resolve("MTActuationActuate", ActuationPlayFn.self)
        )
    }

    deinit {
        close()
    }

    public var isFrameworkAvailable: Bool {
        handle != nil && symbols.missingRequired.isEmpty
    }

    public var missingSymbolNames: [String] {
        symbols.missingRequired
    }

    public var isOpen: Bool {
        lock.lock(); defer { lock.unlock() }
        return motorPointer != nil
    }

    public var activeDevice: TrackpadDeviceInfo? {
        lock.lock(); defer { lock.unlock() }
        return _activeDevice
    }

    public func discoverDevices() throws -> [TrackpadDeviceInfo] {
        try validateSymbols()
        guard let createList = symbols.createList,
              let getID = symbols.getID,
              let actuatorCreate = symbols.actuatorCreate else {
            throw HapticHardwareError.frameworkUnavailable
        }

        guard let cfList = createList()?.takeRetainedValue() else {
            return []
        }

        let count = CFArrayGetCount(cfList)
        var devices: [TrackpadDeviceInfo] = []
        devices.reserveCapacity(count)

        for index in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(cfList, index) else { continue }
            let devPtr = UnsafeMutableRawPointer(mutating: raw)
            var deviceID: UInt64 = 0
            guard getID(devPtr, &deviceID) == 0 else { continue }
            let builtIn = symbols.isBuiltIn?(devPtr) ?? false
            let hasActuator = actuatorCreate(deviceID)?.takeRetainedValue() != nil
            devices.append(TrackpadDeviceInfo(id: deviceID, isBuiltIn: builtIn, hasActuator: hasActuator))
        }
        return devices
    }

    @discardableResult
    public func open(preferExternal: Bool = false) throws -> TrackpadDeviceInfo {
        try validateSymbols()
        lock.lock()
        defer { lock.unlock() }

        // If already open with a matching preference, reuse the open actuator handle.
        if let current = _activeDevice, motorPointer != nil {
            if preferExternal == !current.isBuiltIn {
                return current
            }
            closeLocked()
        }

        guard let createList = symbols.createList,
              let getID = symbols.getID,
              let actuatorCreate = symbols.actuatorCreate,
              let actuatorOpen = symbols.actuatorOpen else {
            throw HapticHardwareError.frameworkUnavailable
        }

        guard let cfList = createList()?.takeRetainedValue(), CFArrayGetCount(cfList) > 0 else {
            throw HapticHardwareError.noTrackpadFound(isLaptop: Self.detectIsLaptop())
        }

        var candidates: [(id: UInt64, builtIn: Bool)] = []
        for index in 0..<CFArrayGetCount(cfList) {
            guard let raw = CFArrayGetValueAtIndex(cfList, index) else { continue }
            let devPtr = UnsafeMutableRawPointer(mutating: raw)
            var deviceID: UInt64 = 0
            if getID(devPtr, &deviceID) == 0 {
                candidates.append((deviceID, symbols.isBuiltIn?(devPtr) ?? false))
            }
        }

        guard !candidates.isEmpty else {
            throw HapticHardwareError.noTrackpadFound(isLaptop: Self.detectIsLaptop())
        }

        let orderedCandidates: [(id: UInt64, builtIn: Bool)]
        if preferExternal {
            orderedCandidates = candidates.filter { !$0.builtIn }
            if orderedCandidates.isEmpty {
                throw HapticHardwareError.noExternalTrackpadFound
            }
        } else {
            orderedCandidates = candidates.sorted { $0.builtIn && !$1.builtIn }
        }

        var lastOpenError: Int32?
        for candidate in orderedCandidates {
            guard let ref = actuatorCreate(candidate.id)?.takeRetainedValue() else { continue }
            let rc = actuatorOpen(ref)
            if rc == 0 {
                let info = TrackpadDeviceInfo(id: candidate.id, isBuiltIn: candidate.builtIn, hasActuator: true)
                motorRef = ref
                motorPointer = Unmanaged.passUnretained(ref as AnyObject).toOpaque()
                _activeDevice = info
                consecutiveFailures = 0
                return info
            } else {
                lastOpenError = rc
            }
        }

        if let code = lastOpenError {
            throw HapticHardwareError.failedToOpenActuator(code: code)
        }
        throw preferExternal ? HapticHardwareError.noExternalTrackpadFound : HapticHardwareError.noForceTouchMotor
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        closeLocked()
    }

    private func closeLocked() {
        if let ref = motorRef {
            _ = symbols.actuatorClose?(ref)
        }
        motorRef = nil
        motorPointer = nil
        _activeDevice = nil
    }

    /// Sends simultaneous sine tones to the Force Touch actuator.
    ///
    /// Safety invariant:
    /// - Individual tone amplitudes are normalized so their sum is strictly `1.0`.
    /// - Overall `level` is strictly clamped to `0.0...1.0`, matching the normal maximum motor strength.
    public func play(tones: [HapticTone], durationMs: Double, level: Float) throws {
        guard !tones.isEmpty, durationMs > 0 else { return }

        lock.lock()
        guard let ptr = motorPointer else {
            lock.unlock()
            throw HapticHardwareError.actuatorNotOpen
        }
        guard let actuationCreate = symbols.actuationCreate,
              let actuationPlay = symbols.actuationPlay else {
            lock.unlock()
            throw HapticHardwareError.frameworkUnavailable
        }

        let safeLevel = min(Float(1.0), max(Float(0.0), level))
        let weightSum = max(tones.reduce(0.0) { $0 + max(0.0, $1.amplitude) }, 0.0001)

        let toneDicts: [[String: Any]] = tones.map { tone in
            let clampedHz = min(4500.0, max(50.0, tone.frequencyHz))
            let normalizedAmp = max(0.0, tone.amplitude) / weightSum
            return [
                "Type": "Sine",
                "Amplitude": normalizedAmp,
                "DurationMS": durationMs,
                "DelayMS": 0.0,
                "FrequencykHz": clampedHz / 1000.0
            ]
        }

        let shape: [String: Any] = [
            "BaseWaveform": [
                "Type": "Gaussian",
                "Amplitude": 0.0,
                "DurationMS": durationMs
            ],
            "Tones": toneDicts
        ]

        guard let actuation = actuationCreate(shape as CFDictionary, 0) else {
            lock.unlock()
            throw HapticHardwareError.actuationFailed(code: -1)
        }

        let rc = actuationPlay(actuation, ptr, 0, safeLevel, 0)
        if rc == 0 {
            consecutiveFailures = 0
            lock.unlock()
            Unmanaged<AnyObject>.fromOpaque(actuation).release()
        } else {
            consecutiveFailures += 1
            let shouldFail = consecutiveFailures >= 5
            if shouldFail {
                closeLocked()
            }
            lock.unlock()
            Unmanaged<AnyObject>.fromOpaque(actuation).release()
            if shouldFail {
                throw HapticHardwareError.actuationFailed(code: rc)
            }
        }
    }

    private func validateSymbols() throws {
        guard handle != nil else {
            throw HapticHardwareError.frameworkUnavailable
        }
        let missing = symbols.missingRequired
        if !missing.isEmpty {
            throw HapticHardwareError.missingPrivateSymbols(missing)
        }
    }

    public static func detectIsLaptop() -> Bool {
        if HardwareCompatibilityChecker.macModelIdentifier().hasPrefix("MacBook") {
            return true
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            IOObjectRelease(service)
            return true
        }
        return false
    }
}
