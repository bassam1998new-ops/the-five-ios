// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoreContracts",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreContracts", targets: ["CoreContracts"]),
    ],
    targets: [
        .target(
            name: "CoreContracts",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreContractsTests",
            dependencies: ["CoreContracts"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
