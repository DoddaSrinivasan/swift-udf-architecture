// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "swift-udf-architecture",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .macCatalyst(.v17)
    ],
    products: [
        .library(
            name: "UDFArchitecture",
            targets: ["UDFArchitecture"]
        ),
        .library(
            name: "UDFArchitectureObservability",
            targets: ["UDFArchitectureObservability"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/open-telemetry/opentelemetry-swift-core.git",
            .upToNextMajor(from: "2.3.0")
        ),
        .package(
            url: "https://github.com/DoddaSrinivasan/opentelemetry-swift-extras.git",
            branch: "main"
        )
    ],
    targets: [
        .target(
            name: "UDFArchitecture"
        ),
        .target(
            name: "UDFArchitectureObservability",
            dependencies: [
                "UDFArchitecture",
                .product(
                    name: "OpenTelemetryExtras",
                    package: "opentelemetry-swift-extras"
                )
            ]
        ),
        .testTarget(
            name: "UDFArchitectureTests",
            dependencies: ["UDFArchitecture"]
        ),
    ]
)
