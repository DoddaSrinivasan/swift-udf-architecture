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
            targets: ["UDFArchitecture"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "UDFArchitecture"
        ),
        .testTarget(
            name: "UDFArchitectureTests",
            dependencies: ["UDFArchitecture"]
        ),
    ],
//    swiftLanguageModes: [.v6]
)
