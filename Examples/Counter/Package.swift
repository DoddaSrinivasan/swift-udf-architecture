// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "CounterExample",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .macCatalyst(.v17)
    ],
    dependencies: [
        .package(name: "swift-udf-architecture", path: "../.."),
        .package(
            url: "https://github.com/swiftwasm/JavaScriptKit.git",
            .upToNextMinor(from: "0.59.0")
        )
    ],
    targets: [
        .target(
            name: "CounterFeature",
            dependencies: [
                .product(name: "UDFArchitecture", package: "swift-udf-architecture")
            ]
        ),
        .executableTarget(
            name: "CounterWeb",
            dependencies: [
                "CounterFeature",
                .product(name: "JavaScriptKit", package: "JavaScriptKit"),
                .product(name: "JavaScriptEventLoop", package: "JavaScriptKit")
            ],
            swiftSettings: [
                .enableExperimentalFeature("Extern")
            ],
            plugins: [
                .plugin(name: "BridgeJS", package: "JavaScriptKit")
            ]
        ),
        .target(
            name: "CounterUI",
            dependencies: ["CounterFeature"]
        )
    ],
    swiftLanguageModes: [.v6]
)
