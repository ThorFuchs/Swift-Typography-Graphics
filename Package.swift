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
        // Wave 1 candidate: Swift-Typography PR #21 (public glyph geometry, CT-T01I) by revision, for
        // the native provider. Integration pin only; return to semver after the release train.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "98e9ccc4392b675d9f835257220fc2cb2b27d5ec"),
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
