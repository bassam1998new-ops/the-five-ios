// swift-tools-version: 6.2
import PackageDescription

/// Amazon's face-liveness kit, kept apart so that everything else builds and tests without it.
/// Apache-2.0: https://github.com/aws-amplify/amplify-ui-swift-liveness
let package = Package(
    name: "FaceCheckAWS",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "FaceCheckAWS", targets: ["FaceCheckAWS"]),
    ],
    dependencies: [
        .package(path: "../../Packages/CoreContracts"),
        .package(path: "../../Packages/DesignSystem"),
        .package(url: "https://github.com/aws-amplify/amplify-ui-swift-liveness", from: "1.7.0"),
    ],
    targets: [
        .target(
            name: "FaceCheckAWS",
            dependencies: [
                .product(name: "CoreContracts", package: "CoreContracts"),
                .product(name: "DesignSystem", package: "DesignSystem"),
                .product(name: "FaceLiveness", package: "amplify-ui-swift-liveness"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
