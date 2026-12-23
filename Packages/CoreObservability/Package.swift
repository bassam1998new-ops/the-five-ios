// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoreObservability",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreObservability", targets: ["CoreObservability"]),
    ],
    targets: [
        .target(
            name: "CoreObservability",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreObservabilityTests",
            dependencies: ["CoreObservability"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
