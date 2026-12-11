// swift-tools-version: 5.6
//
// Vendored copy of the ONNX Runtime Swift package (MIT, see LICENSE), taken
// unchanged from upstream revision 12ce7374c86944e1f68f3a866d10105d8357f074
// (ONNX Runtime 1.20.0). The upstream package repository is no longer
// reachable, so a clean Xcode build could not resolve it; this local package
// keeps the exact same Objective-C bindings and uses OpenMates' pinned archive.
//
// Changes from upstream: the unused onnxruntime_extensions product and binary,
// the test targets and the training sources were removed, and the binary is a
// local archive of the official release files (PROVENANCE.md) because its
// download host no longer serves it.
// Used by SocialHub's native read-aloud runtime.

import PackageDescription

let package = Package(
    name: "onnxruntime",
    platforms: [.iOS(.v13),
                .macOS(.v11)],
    products: [
        .library(name: "onnxruntime",
                 type: .static,
                 targets: ["OnnxRuntimeBindings"]),
    ],
    dependencies: [],
    targets: [
        .target(name: "OnnxRuntimeBindings",
                dependencies: ["onnxruntime"],
                path: "objectivec",
                cxxSettings: [
                    .define("SPM_BUILD"),
                ]),
        .binaryTarget(
            name: "onnxruntime",
            url: "https://raw.githubusercontent.com/glowingkitty/OpenMates/eda802f789a2dcffc75d9adae3dd5ea14f98121b/apple/Vendor/onnxruntime-spm/onnxruntime-c-1.20.0.zip",
            checksum: "86c39537734cf9666ea4d6beb6aeb1860cb535daacdc601cfdd606236410d251"
        ),
    ],
    cxxLanguageStandard: .cxx17
)
