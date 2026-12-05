// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChiffresKit",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(name: "ChiffresCore", targets: ["ChiffresCore"]),
        .library(name: "ChiffresPDF", targets: ["ChiffresPDF"]),
        .library(name: "ChiffresMigration", targets: ["ChiffresMigration"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "ChiffresCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .target(
            name: "ChiffresPDF",
            dependencies: ["ChiffresCore"]
        ),
        .target(
            name: "ChiffresMigration",
            dependencies: ["ChiffresCore", "ChiffresPDF"]
        ),
        .testTarget(
            name: "ChiffresKitTests",
            dependencies: ["ChiffresCore", "ChiffresPDF", "ChiffresMigration"]
        )
    ]
)
