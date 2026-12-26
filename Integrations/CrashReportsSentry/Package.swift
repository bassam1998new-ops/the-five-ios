// swift-tools-version: 6.2
import PackageDescription

/// Sentry's crash reporter, kept apart so that everything else builds and tests without it.
/// MIT: https://github.com/getsentry/sentry-cocoa
let package = Package(
    name: "CrashReportsSentry",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "CrashReportsSentry", targets: ["CrashReportsSentry"]),
    ],
    dependencies: [
        .package(path: "../../Packages/CoreObservability"),
        .package(url: "https://github.com/getsentry/sentry-cocoa", from: "9.38.0"),
    ],
    targets: [
        .target(
            name: "CrashReportsSentry",
            dependencies: [
                .product(name: "CoreObservability", package: "CoreObservability"),
                .product(name: "Sentry", package: "sentry-cocoa"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
