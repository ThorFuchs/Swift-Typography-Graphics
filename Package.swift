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
        // Wave 2 candidate: Swift-Typography PR #21 + availability per projection (Fonts 8411d3c) by revision, for
        // the native provider. Integration pin only; return to semver after the release train.
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "d163a6e1fe806a431aaa76297139e87ee5729997"),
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
