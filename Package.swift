// swift-tools-version: 6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [.swiftLanguageMode(.v6)]

// Platform-independent model and logic. Builds on Linux too, so the
// layout planner, migrations and search can be tested without a Mac.
var targets: [Target] = [
    .target(name: "IcyCore", swiftSettings: swiftSettings),
    .testTarget(name: "IcyCoreTests", dependencies: ["IcyCore"], swiftSettings: swiftSettings),
]
var products: [Product] = [
    .library(name: "IcyCore", targets: ["IcyCore"]),
]

#if os(macOS)
// The macOS app: AppKit, SwiftUI and the WindowServer shim.
targets.append(
    .executableTarget(
        name: "Icy",
        dependencies: ["IcyCore"],
        exclude: ["Resources/Info.plist", "Resources/Icy.entitlements"],
        swiftSettings: swiftSettings,
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("Carbon"),
            .linkedFramework("ScreenCaptureKit"),
            .linkedFramework("ServiceManagement"),
        ]
    )
)
products.append(.executable(name: "Icy", targets: ["Icy"]))
#endif

let package = Package(
    name: "Icy",
    defaultLocalization: "en",
    platforms: [.macOS("27.0")],
    products: products,
    targets: targets
)
