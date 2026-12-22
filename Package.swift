// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VIXI",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "HapticCore",
            targets: ["HapticCore"]
        ),
        .executable(
            name: "VIXI",
            targets: ["HapticApp"]
        )
    ],
    targets: [
        .target(
            name: "HapticCore",
            dependencies: [],
            path: "Sources/HapticCore",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("Foundation")
            ]
        ),
        .executableTarget(
            name: "HapticApp",
            dependencies: ["HapticCore"],
            path: "Sources/HapticApp",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("AVFoundation")
            ]
        ),
        .executableTarget(
            name: "HapticTestRunner",
            dependencies: ["HapticCore"],
            path: "Tests/HapticTestRunner"
        )
    ]
)
