// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FuzzyFinder",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "FuzzyFinderCore",
            targets: ["FuzzyFinderCore"]
        ),
        .executable(
            name: "FuzzyFinder",
            targets: ["FuzzyFinder"]
        )
    ],
    targets: [
        .target(
            name: "FuzzyFinderCore",
            path: "Sources/FuzzyFinderCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "FuzzyFinder",
            dependencies: ["FuzzyFinderCore"],
            path: "Sources/FuzzyFinder",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "FuzzyFinderTests",
            dependencies: ["FuzzyFinderCore"],
            path: "Tests/FuzzyFinderTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
