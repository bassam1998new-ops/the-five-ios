// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoreEntitlements",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreEntitlements", targets: ["CoreEntitlements"]),
    ],
    dependencies: [
        .package(path: "../CoreContracts"),
    ],
    targets: [
        .target(
            name: "CoreEntitlements",
            dependencies: [
                .product(name: "CoreContracts", package: "CoreContracts"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "CoreEntitlementsTests",
            dependencies: [
                "CoreEntitlements",
                .product(name: "CoreContracts", package: "CoreContracts"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
