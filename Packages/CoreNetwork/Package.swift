// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoreNetwork",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreNetwork", targets: ["CoreNetwork"]),
    ],
    dependencies: [
        .package(path: "../CoreObservability"),
    ],
    targets: [
        .target(
            name: "CoreNetwork",
            dependencies: [
                .product(name: "CoreObservability", package: "CoreObservability"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreNetworkTests",
            dependencies: [
                "CoreNetwork",
                .product(name: "CoreObservability", package: "CoreObservability"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
