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
            name: "SwiftUDFArchitecture",
            targets: ["SwiftUDFArchitecture"]
        ),
    ],
    targets: [
        .target(
            name: "SwiftUDFArchitecture"
        ),
        .testTarget(
            name: "SwiftUDFArchitectureTests",
            dependencies: ["SwiftUDFArchitecture"]
        ),
    ]
)
