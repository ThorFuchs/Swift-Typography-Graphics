// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Swift-Typography-Graphics",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TypographyGraphics", targets: ["TypographyGraphics"]),
        .library(name: "TypographyDiagrams", targets: ["TypographyDiagrams"]),
        .executable(name: "typography-atlas", targets: ["TypographyAtlas"])
    ],
    dependencies: [
        // Swift-Typography 0.2.0 = the former integration pin 119a54f on Swift-Fonts 0.3.0.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", .upToNextMinor(from: "0.2.0")),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", .upToNextMinor(from: "0.3.1")),
    ],
    targets: [
        .target(name: "TypographyGraphics", dependencies: [
            .product(name: "Typography", package: "Swift-Typography"),
        ]),
        .target(name: "TypographyDiagrams", dependencies: [
            "TypographyGraphics",
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        ]),
        .executableTarget(name: "TypographyAtlas", dependencies: ["TypographyGraphics"]),
        .testTarget(name: "TypographyGraphicsTests", dependencies: ["TypographyGraphics"]),
        .testTarget(name: "TypographyDiagramsTests", dependencies: ["TypographyDiagrams", "TypographyGraphics"])
    ]
)
