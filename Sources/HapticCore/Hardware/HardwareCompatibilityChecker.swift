import Darwin
import Foundation

/// Detailed hardware & OS compatibility report for Force Touch haptic speech.
public struct HardwareDiagnosticsReport: Equatable, Sendable {
    public let macModel: String
    public let architecture: String
    public let macOSVersionString: String
    public let macOSMajorVersion: Int
    public let isOSVersionSupported: Bool
    public let isFrameworkLoaded: Bool
    public let missingSymbols: [String]
    public let devices: [TrackpadDeviceInfo]
    public let isSupported: Bool
    public let statusSummary: String
    public let recommendation: String?

    public var hasBuiltInTrackpad: Bool {
        devices.contains { $0.isBuiltIn && $0.hasActuator }
    }

    public var hasExternalTrackpad: Bool {
        devices.contains { !$0.isBuiltIn && $0.hasActuator }
    }

    public init(
        macModel: String,
        architecture: String,
        macOSVersionString: String,
        macOSMajorVersion: Int,
        isOSVersionSupported: Bool,
        isFrameworkLoaded: Bool,
        missingSymbols: [String],
        devices: [TrackpadDeviceInfo],
        isSupported: Bool,
        statusSummary: String,
        recommendation: String?
    ) {
        self.macModel = macModel
        self.architecture = architecture
        self.macOSVersionString = macOSVersionString
        self.macOSMajorVersion = macOSMajorVersion
        self.isOSVersionSupported = isOSVersionSupported
        self.isFrameworkLoaded = isFrameworkLoaded
        self.missingSymbols = missingSymbols
        self.devices = devices
        self.isSupported = isSupported
        self.statusSummary = statusSummary
        self.recommendation = recommendation
    }
}

/// Checks whether the current Mac meets OS, private framework, and Force Touch hardware requirements.
public struct HardwareCompatibilityChecker: Sendable {
    private let actuator: TrackpadActuatorProtocol

    public init(actuator: TrackpadActuatorProtocol) {
        self.actuator = actuator
    }

    public func evaluate(
        macModel: String = HardwareCompatibilityChecker.macModelIdentifier(),
        architecture: String = HardwareCompatibilityChecker.cpuArchitecture(),
        osVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> HardwareDiagnosticsReport {
        let isAppleSilicon = architecture.lowercased().contains("arm64")
        let minOS = isAppleSilicon ? 12 : 13
        let osSupported = osVersion.majorVersion >= minOS
        let versionStr = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"

        let missingSymbols: [String]
        if let mt = actuator as? MultitouchTrackpadController {
            missingSymbols = mt.missingSymbolNames
        } else {
            missingSymbols = actuator.isFrameworkAvailable ? [] : ["MultitouchSupport"]
        }

        let frameworkLoaded = actuator.isFrameworkAvailable
        var devices: [TrackpadDeviceInfo] = []
        var discoveryError: HapticHardwareError?

        if frameworkLoaded {
            do {
                devices = try actuator.discoverDevices()
            } catch let err as HapticHardwareError {
                discoveryError = err
            } catch {
                discoveryError = .frameworkUnavailable
            }
        }

        let hasActuator = devices.contains { $0.hasActuator }

        if !osSupported {
            return HardwareDiagnosticsReport(
                macModel: macModel,
                architecture: architecture,
                macOSVersionString: versionStr,
                macOSMajorVersion: osVersion.majorVersion,
                isOSVersionSupported: false,
                isFrameworkLoaded: frameworkLoaded,
                missingSymbols: missingSymbols,
                devices: devices,
                isSupported: false,
                statusSummary: "Unsupported macOS version (\(versionStr))",
                recommendation: "VIXI requires macOS \(minOS) or later on \(isAppleSilicon ? "Apple Silicon" : "Intel") Macs."
            )
        }

        if !frameworkLoaded {
            return HardwareDiagnosticsReport(
                macModel: macModel,
                architecture: architecture,
                macOSVersionString: versionStr,
                macOSMajorVersion: osVersion.majorVersion,
                isOSVersionSupported: true,
                isFrameworkLoaded: false,
                missingSymbols: missingSymbols,
                devices: [],
                isSupported: false,
                statusSummary: "Trackpad haptic framework unavailable",
                recommendation: "Apple's private MultitouchSupport APIs could not be resolved on this macOS version."
            )
        }

        if let err = discoveryError {
            return HardwareDiagnosticsReport(
                macModel: macModel,
                architecture: architecture,
                macOSVersionString: versionStr,
                macOSMajorVersion: osVersion.majorVersion,
                isOSVersionSupported: true,
                isFrameworkLoaded: true,
                missingSymbols: [],
                devices: devices,
                isSupported: false,
                statusSummary: "Hardware check failed",
                recommendation: err.localizedDescription
            )
        }

        if !hasActuator {
            let isLaptop = macModel.hasPrefix("MacBook")
            return HardwareDiagnosticsReport(
                macModel: macModel,
                architecture: architecture,
                macOSVersionString: versionStr,
                macOSMajorVersion: osVersion.majorVersion,
                isOSVersionSupported: true,
                isFrameworkLoaded: true,
                missingSymbols: [],
                devices: devices,
                isSupported: false,
                statusSummary: devices.isEmpty ? "No Force Touch trackpad found" : "Trackpad lacks Force Touch motor",
                recommendation: isLaptop
                    ? "VIXI requires a MacBook with a Force Touch trackpad (2015 or newer) or an external Magic Trackpad 2+."
                    : "Connect an external Magic Trackpad 2 or newer to use VIXI on this desktop Mac."
            )
        }

        let builtIn = devices.contains { $0.isBuiltIn && $0.hasActuator }
        let external = devices.contains { !$0.isBuiltIn && $0.hasActuator }
        let summary: String
        if builtIn && external {
            summary = "Ready (Built-in & External Force Touch trackpads)"
        } else if builtIn {
            summary = "Ready (Built-in Force Touch trackpad)"
        } else {
            summary = "Ready (External Magic Trackpad)"
        }

        return HardwareDiagnosticsReport(
            macModel: macModel,
            architecture: architecture,
            macOSVersionString: versionStr,
            macOSMajorVersion: osVersion.majorVersion,
            isOSVersionSupported: true,
            isFrameworkLoaded: true,
            missingSymbols: [],
            devices: devices,
            isSupported: true,
            statusSummary: summary,
            recommendation: nil
        )
    }

    public static func macModelIdentifier() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    public static func cpuArchitecture() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        return withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
    }
}
