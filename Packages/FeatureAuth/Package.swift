// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FeatureAuth",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "FeatureAuth", targets: ["FeatureAuth"])],
    dependencies: [
        .package(path: "../CoreAuth"),
        .package(path: "../CoreNetwork"),
        .package(path: "../DesignSystem"),
    ],
    targets: [
        .target(
            name: "FeatureAuth",
            dependencies: [
                .product(name: "CoreAuth", package: "CoreAuth"),
                .product(name: "CoreNetwork", package: "CoreNetwork"),
                .product(name: "DesignSystem", package: "DesignSystem"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6), .treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "FeatureAuthTests",
            dependencies: [
                "FeatureAuth",
                .product(name: "CoreAuth", package: "CoreAuth"),
                .product(name: "CoreNetwork", package: "CoreNetwork"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6), .treatAllWarnings(as: .error)]
        ),
    ]
)
