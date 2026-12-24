// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FeatureFinance",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "FeatureFinance", targets: ["FeatureFinance"]),
    ],
    dependencies: [
        .package(path: "../CoreContracts"),
        .package(path: "../CoreAuth"),
        .package(path: "../CoreNetwork"),
        .package(path: "../CoreEntitlements"),
        .package(path: "../DesignSystem"),
    ],
    targets: [
        .target(
            name: "FeatureFinance",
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
            name: "FeatureFinanceTests",
            dependencies: ["FeatureFinance"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
