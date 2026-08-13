// swift-tools-version: 6.0
import PackageDescription

// BuzzCore wraps the Rust protocol/crypto core (buzz-core + buzz-sdk) exposed
// through the `buzz-ffi` crate as a UniFFI-generated Swift module.
//
// The binary artifact and the generated `buzz_ffi.swift` are produced by
// `scripts/ios-build-core.sh` and are NOT checked in — run that script once
// before building. See ios/README.md.
let package = Package(
    name: "BuzzCore",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "BuzzCore", targets: ["BuzzCore"]),
    ],
    targets: [
        .binaryTarget(
            name: "BuzzCoreFFI",
            path: "Frameworks/BuzzCoreFFI.xcframework"
        ),
        .target(
            name: "BuzzCore",
            dependencies: ["BuzzCoreFFI"],
            path: "Sources/BuzzCore"
        ),
        .testTarget(
            name: "BuzzCoreTests",
            dependencies: ["BuzzCore"],
            path: "Tests/BuzzCoreTests"
        ),
    ],
    // The UniFFI-generated bindings (Sources/BuzzCore/Generated/buzz_ffi.swift)
    // are not written against Swift 6's strict-concurrency language mode, so
    // build this package in Swift 5 mode. Our own sources are concurrency-safe.
    swiftLanguageModes: [.v5]
)
