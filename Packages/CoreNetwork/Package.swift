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
        .package(path: "../CoreAuth"),
        .package(path: "../CoreContracts"),
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.14.4"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.4.0"),
        .package(url: "https://github.com/apple/swift-http-types", from: "1.9.0"),
    ],
    targets: [
        .target(
            name: "CoreNetwork",
            dependencies: [
                .product(name: "CoreObservability", package: "CoreObservability"),
                .product(name: "CoreAuth", package: "CoreAuth"),
                .product(name: "CoreContracts", package: "CoreContracts"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
            ],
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
                .product(name: "CoreObservability", package: "CoreObservability"),
                .product(name: "CoreAuth", package: "CoreAuth"),
                .product(name: "CoreContracts", package: "CoreContracts"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
