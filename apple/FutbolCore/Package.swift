// swift-tools-version: 6.0
// Apple_Core: the platform-free match logic for the Watch_App and the
// iOS_Companion. Foundation only (no SwiftUI, HealthKit, WatchKit or
// WatchConnectivity), so `swift test` runs on the Mac and in the official
// `swift` Docker image on the Build_Host (scripts/apple.sh core-test,
// core-test-docker). Swift 6 language mode (tools version 6.0 default).
import PackageDescription

let package = Package(
    name: "FutbolCore",
    // watchOS 10 and iOS 17 are the app deployment targets (design "Technology
    // stack"); macOS 14 is only for `swift test` on the Mac.
    platforms: [
        .watchOS(.v10),
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "FutbolCore", targets: ["FutbolCore"]),
    ],
    targets: [
        .target(name: "FutbolCore"),
        .testTarget(name: "FutbolCoreTests", dependencies: ["FutbolCore"]),
        // Plain `import FutbolCore` (no @testable): fails to compile when API that phase 8
        // needs is internal (plan section 2 "Access control").
        .testTarget(name: "FutbolCoreApiTests", dependencies: ["FutbolCore"]),
    ],
    swiftLanguageModes: [.v6]
)
