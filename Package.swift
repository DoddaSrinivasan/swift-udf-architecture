// swift-tools-version: 6.4

import PackageDescription

// Match Skip's own product-linkage gating: build dynamically only when Skip requests it
// (SKIP_BRIDGE / SKIP_DYNAMIC_LIBRARIES). Otherwise use automatic linkage, so platforms without a
// dynamic loader (e.g. wasm) link the library statically.
let libraryType: Product.Library.LibraryType? =
    ((Context.environment["SKIP_DYNAMIC_LIBRARIES"] ?? "0") != "0"
        || (Context.environment["SKIP_BRIDGE"] ?? "0") != "0") ? .dynamic : nil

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
            type: libraryType,
            targets: ["UDFArchitecture"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/skiptools/skip.git",
            from: "1.9.11"
        ),
        .package(
            url: "https://github.com/skiptools/skip-model.git",
            from: "1.8.0"
        ),
        .package(
            url: "https://github.com/skiptools/skip-fuse.git",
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
        // The AI skills' examples, compiled and run here so they can't drift from the API.
        .testTarget(
            name: "SkillExamplesTests",
            dependencies: ["UDFArchitecture"],
            path: "skills",
            exclude: [
                "udf-feature/SKILL.md",
                "udf-feature/references",
                "udf-testing/SKILL.md"
            ],
            sources: [
                "udf-feature/examples",
                "udf-testing/examples"
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

// Gradle/Xcode never set WASM=1, so this drops skipstone for wasm builds only. Without it, skipstone
// emits resource files, SwiftPM generates a `Bundle.module` accessor (umbrella Foundation), and that
// links CoreFoundation + the ~40MB ICU tables into the wasm binary.
if (Context.environment["WASM"] ?? "0") != "0" {
    package.targets.first { $0.name == "UDFArchitecture" }?.plugins = []
}
