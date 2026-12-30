// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ResolvBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ResolvBarHelperShared", targets: ["ResolvBarHelperShared"]),
        .library(name: "ResolvBarCore", targets: ["ResolvBarCore"]),
        .executable(name: "ResolvBarHelper", targets: ["ResolvBarHelper"]),
        .executable(name: "ResolvBar", targets: ["ResolvBar"])
    ],
    targets: [
        .target(
            name: "ResolvBarHelperShared",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "ResolvBarCore",
            dependencies: ["ResolvBarHelperShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "ResolvBarHelper",
            dependencies: ["ResolvBarHelperShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "ResolvBar",
            dependencies: ["ResolvBarCore", "ResolvBarHelperShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "ResolvBarCoreTests",
            dependencies: ["ResolvBarHelperShared", "ResolvBarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
