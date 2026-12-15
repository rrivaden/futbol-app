// swift-tools-version: 6.0
// Linux check harness for the Watch_App (phase 8 plan, section 1.2) and the iOS_Companion (phase 9
// plan, D2). It compiles only the Foundation-only part of each app, `FutbolWatch/Logic` and
// `FutbolPhone/Logic`, against Apple_Core and runs the tests in
// `FutbolWatchTests/Logic`, so the Build_Host can check the app's rules in the official `swift`
// Docker image. Xcode does not use this manifest: the apps build from Futbol.xcodeproj
// (generated from project.yml), where the same files are part of the FutbolWatch target.
//
//   docker run --rm --init --user "$(id -u):$(id -g)" -e HOME=/tmp -e FUTBOL_SHARED_DIR=/src/shared \
//     -v "$(realpath .):/src" -w /src/apple swift:6.4.2-bookworm \
//     swift test --scratch-path /src/apple/build/watch-logic-linux
import PackageDescription

let package = Package(
    name: "FutbolWatchLinuxCheck",
    platforms: [
        .watchOS(.v10),
        .iOS(.v17),
        .macOS(.v14),
    ],
    dependencies: [
        .package(path: "FutbolCore"),
    ],
    targets: [
        .target(
            name: "FutbolWatch",
            dependencies: [.product(name: "FutbolCore", package: "FutbolCore")],
            path: "FutbolWatch/Logic"
        ),
        .testTarget(
            name: "FutbolWatchTests",
            dependencies: ["FutbolWatch", .product(name: "FutbolCore", package: "FutbolCore")],
            path: "FutbolWatchTests/Logic"
        ),
        .target(
            name: "FutbolPhone",
            dependencies: [.product(name: "FutbolCore", package: "FutbolCore")],
            path: "FutbolPhone/Logic"
        ),
        .testTarget(
            name: "FutbolPhoneTests",
            dependencies: ["FutbolPhone", .product(name: "FutbolCore", package: "FutbolCore")],
            path: "FutbolPhoneTests/Logic"
        ),
    ],
    swiftLanguageModes: [.v6]
)
