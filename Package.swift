// swift-tools-version: 6.3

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
            type: .dynamic,
            targets: ["UDFArchitecture"]
        ),
        // Automatic-linkage variant for platforms without a dynamic loader (e.g. wasm).
        .library(
            name: "UDFArchitectureStatic",
            targets: ["UDFArchitecture"]
        )
    ],
    dependencies: [
        .package(
            url: "https://source.skip.tools/skip.git",
            from: "1.9.11"
        ),
        .package(
            url: "https://source.skip.tools/skip-model.git",
            from: "1.8.0"
        ),
        .package(
            url: "https://source.skip.tools/skip-fuse.git",
            "1.0.3"..<"2.0.0"
        ),
    ],
    targets: [
        .target(
            name: "UDFArchitecture",
            dependencies: [
                .product(
                    name: "SkipFuse",
                    package: "skip-fuse",
                    condition: .when(platforms: [.iOS, .macOS, .macCatalyst, .tvOS, .watchOS, .android, .linux])
                ),
                .product(
                    name: "SkipModel",
                    package: "skip-model",
                    condition: .when(platforms: [.iOS, .macOS, .macCatalyst, .tvOS, .watchOS, .android, .linux])
                )
            ],
            plugins: [
                .plugin(name: "skipstone", package: "skip")
            ]
        ),
        .testTarget(
            name: "UDFArchitectureTests",
            dependencies: ["UDFArchitecture"]
        ),
    ],
//    swiftLanguageModes: [.v6]
)
