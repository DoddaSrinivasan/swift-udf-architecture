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
        )
    ],
    dependencies: [
        .package(
            url: "https://source.skip.tools/skip.git",
            from: "1.2.0"
        ),
        .package(
            url: "https://source.skip.tools/skip-model.git",
            from: "1.0.0"
        ),
        .package(
            url: "https://source.skip.tools/skip-fuse.git",
            "0.0.0"..<"2.0.0"
        ),
    ],
    targets: [
        .target(
            name: "UDFArchitecture",
            dependencies: [
                .product(name: "SkipFuse", package: "skip-fuse"),
                .product(name: "SkipModel", package: "skip-model")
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
