// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Resolvbar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ResolvbarHelperShared", targets: ["ResolvbarHelperShared"]),
        .library(name: "ResolvbarCore", targets: ["ResolvbarCore"]),
        .executable(name: "ResolvbarHelper", targets: ["ResolvbarHelper"]),
        .executable(name: "Resolvbar", targets: ["Resolvbar"])
    ],
    targets: [
        .target(
            name: "ResolvbarHelperShared",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "ResolvbarCore",
            dependencies: ["ResolvbarHelperShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "ResolvbarHelper",
            dependencies: ["ResolvbarHelperShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "Resolvbar",
            dependencies: ["ResolvbarCore", "ResolvbarHelperShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "ResolvbarCoreTests",
            dependencies: ["ResolvbarHelperShared", "ResolvbarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
