// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TheFive",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreContracts", targets: ["CoreContracts"]),
        .library(name: "CoreAuth", targets: ["CoreAuth"]),
        .library(name: "CoreObservability", targets: ["CoreObservability"]),
        .library(name: "CoreNetwork", targets: ["CoreNetwork"]),
        .library(name: "CoreEntitlements", targets: ["CoreEntitlements"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "FeatureAuth", targets: ["FeatureAuth"]),
        .library(name: "FeatureHR", targets: ["FeatureHR"]),
        .library(name: "FeatureWorkplace", targets: ["FeatureWorkplace"]),
        .library(name: "FeatureFinance", targets: ["FeatureFinance"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.14.4"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.4.0"),
        .package(url: "https://github.com/apple/swift-http-types", from: "1.9.0"),
    ],
    targets: [
        .target(
            name: "CoreContracts",
            path: "Packages/CoreContracts/Sources/CoreContracts",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreContractsTests",
            dependencies: ["CoreContracts"],
            path: "Packages/CoreContracts/Tests/CoreContractsTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "CoreAuth",
            path: "Packages/CoreAuth/Sources/CoreAuth",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreAuthTests",
            dependencies: ["CoreAuth"],
            path: "Packages/CoreAuth/Tests/CoreAuthTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "CoreObservability",
            path: "Packages/CoreObservability/Sources/CoreObservability",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreObservabilityTests",
            dependencies: ["CoreObservability"],
            path: "Packages/CoreObservability/Tests/CoreObservabilityTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "CoreNetwork",
            dependencies: [
                "CoreContracts",
                "CoreObservability",
                "CoreAuth",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
            ],
            path: "Packages/CoreNetwork/Sources/CoreNetwork",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ],
            plugins: [
                .plugin(name: "OpenAPIGenerator", package: "swift-openapi-generator"),
            ]
        ),
        .testTarget(
            name: "CoreNetworkTests",
            dependencies: [
                "CoreNetwork",
                "CoreObservability",
                "CoreAuth",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            path: "Packages/CoreNetwork/Tests/CoreNetworkTests",
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "CoreEntitlements",
            dependencies: [
                "CoreContracts",
            ],
            path: "Packages/CoreEntitlements/Sources/CoreEntitlements",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreEntitlementsTests",
            dependencies: ["CoreEntitlements", "CoreContracts"],
            path: "Packages/CoreEntitlements/Tests/CoreEntitlementsTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "DesignSystem",
            path: "Packages/DesignSystem/Sources/DesignSystem",
            resources: [
                .process("Resources"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "DesignSystemTests",
            dependencies: ["DesignSystem"],
            path: "Packages/DesignSystem/Tests/DesignSystemTests",
            resources: [
                .copy("Fixtures/tokens.json"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "FeatureAuth",
            dependencies: ["CoreAuth", "CoreNetwork", "DesignSystem"],
            path: "Packages/FeatureAuth/Sources/FeatureAuth",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "FeatureAuthTests",
            dependencies: ["FeatureAuth", "CoreAuth", "CoreNetwork"],
            path: "Packages/FeatureAuth/Tests/FeatureAuthTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "FeatureHR",
            dependencies: [
                "CoreContracts",
                "CoreAuth",
                "CoreNetwork",
                "CoreEntitlements",
                "DesignSystem",
            ],
            path: "Packages/FeatureHR/Sources/FeatureHR",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "FeatureHRTests",
            dependencies: [
                "FeatureHR", "DesignSystem", "CoreAuth", "CoreNetwork", "CoreContracts", "CoreEntitlements",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            path: "Packages/FeatureHR/Tests/FeatureHRTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "FeatureWorkplace",
            dependencies: [
                "CoreContracts",
                "CoreAuth",
                "CoreNetwork",
                "CoreEntitlements",
                "DesignSystem",
            ],
            path: "Packages/FeatureWorkplace/Sources/FeatureWorkplace",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "FeatureWorkplaceTests",
            dependencies: ["FeatureWorkplace"],
            path: "Packages/FeatureWorkplace/Tests/FeatureWorkplaceTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "FeatureFinance",
            dependencies: [
                "CoreContracts",
                "CoreAuth",
                "CoreNetwork",
                "CoreEntitlements",
                "DesignSystem",
            ],
            path: "Packages/FeatureFinance/Sources/FeatureFinance",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "FeatureFinanceTests",
            dependencies: ["FeatureFinance"],
            path: "Packages/FeatureFinance/Tests/FeatureFinanceTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
