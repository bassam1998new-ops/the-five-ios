// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FeatureHR",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "FeatureHR", targets: ["FeatureHR"]),
    ],
    dependencies: [
        .package(path: "../CoreContracts"),
        .package(path: "../CoreAuth"),
        .package(path: "../CoreNetwork"),
        .package(path: "../CoreEntitlements"),
        .package(path: "../DesignSystem"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-http-types", from: "1.9.0"),
    ],
    targets: [
        .target(
            name: "FeatureHR",
            dependencies: [
                .product(name: "CoreContracts", package: "CoreContracts"),
                .product(name: "CoreAuth", package: "CoreAuth"),
                .product(name: "CoreNetwork", package: "CoreNetwork"),
                .product(name: "CoreEntitlements", package: "CoreEntitlements"),
                .product(name: "DesignSystem", package: "DesignSystem"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "FeatureHRTests",
            dependencies: [
                "FeatureHR",
                .product(name: "CoreContracts", package: "CoreContracts"),
                .product(name: "CoreAuth", package: "CoreAuth"),
                .product(name: "CoreEntitlements", package: "CoreEntitlements"),
                .product(name: "CoreNetwork", package: "CoreNetwork"),
                .product(name: "DesignSystem", package: "DesignSystem"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
