// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoreAuth",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreAuth", targets: ["CoreAuth"]),
    ],
    targets: [
        .target(
            name: "CoreAuth",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreAuthTests",
            dependencies: ["CoreAuth"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
