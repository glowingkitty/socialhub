// swift-tools-version:6.0
// Platform-independent SocialHub logic for the Apple app: models, fixtures, grouping,
// contact-link parsing and the repository seam. Foundation only (no SwiftUI/UIKit), so it
// also compiles on Linux. Views live in the app target (apple/SocialHub).
import PackageDescription

let package = Package(
    name: "SocialHubKit",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS("26.0")],
    products: [.library(name: "SocialHubKit", targets: ["SocialHubKit"])],
    targets: [
        .target(name: "SocialHubKit"),
        .testTarget(name: "SocialHubKitTests", dependencies: ["SocialHubKit"]),
    ]
)
