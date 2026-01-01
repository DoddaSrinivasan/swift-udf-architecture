// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription
import CompilerPluginSupport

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
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/open-telemetry/opentelemetry-swift-core.git",
            .upToNextMajor(from: "2.3.0")
        ),
        .package(
            url: "https://github.com/swiftlang/swift-syntax.git",
            from: "602.0.0-latest"
        ),
    ],
    targets: [
        .target(
            name: "UDFArchitecture"
        ),
        .target(
            name: "UDFArchitectureObservability",
            dependencies: [
                "UDFArchitecture",
                "UDFArchitectureObservabilityMacros",
                .product(
                    name: "OpenTelemetryConcurrency",
                    package: "opentelemetry-swift-core"
                ),
            ]
        ),
        .macro(
            name: "UDFArchitectureObservabilityMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax")
            ]
        ),
        .testTarget(
            name: "UDFArchitectureTests",
            dependencies: ["UDFArchitecture"]
        ),
    ]
)
