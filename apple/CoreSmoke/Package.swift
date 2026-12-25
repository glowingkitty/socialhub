// swift-tools-version:6.0
// Linux smoke test of the Swift ↔ C boundary of the shared core: the app's own FFICore.swift
// (symlinked) against crates/socialhub-apple-core built as a static library, plus CoreClient
// and LiveSession from SocialHubKit. Offline only (guest identity, journal, restore).
//
//   scripts/cargo.sh build -p socialhub-apple-core
//   PATH=.tools/swift/usr/bin:$PATH swift test --package-path apple/CoreSmoke --build-path .local/coresmoke-build
//
// Not part of the app or its Xcode project; the Mac build links the same header and library
// through build/core/SocialHubCore.xcframework.
import PackageDescription

let package = Package(
    name: "CoreSmoke",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../SocialHubKit")],
    targets: [
        .systemLibrary(name: "SocialHubCore", path: "Sources/SocialHubCore"),
        .testTarget(
            name: "CoreSmokeTests",
            dependencies: ["SocialHubCore", .product(name: "SocialHubKit", package: "SocialHubKit")],
            // Like the app target (Swift 5 mode), with stricter concurrency checks than its "targeted".
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-strict-concurrency=complete"])],
            linkerSettings: [
                .unsafeFlags(["-L", Context.packageDirectory + "/../../target/debug"]),
                .unsafeFlags(["-L", Context.packageDirectory + "/../build/core/macos"], .when(platforms: [.macOS])),
                // CI jobs unpack only the prepared xcframework; its Mac slice is the same library.
                .unsafeFlags(["-L", Context.packageDirectory + "/../build/core/SocialHubCore.xcframework/macos-arm64_x86_64"],
                             .when(platforms: [.macOS])),
                .linkedFramework("Security", .when(platforms: [.macOS])),
                .linkedFramework("SystemConfiguration", .when(platforms: [.macOS])),
                .linkedLibrary("m"), .linkedLibrary("dl"), .linkedLibrary("pthread"),
            ]
        ),
    ]
)
