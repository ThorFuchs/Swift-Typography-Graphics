// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Swift-Typography-Graphics",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TypographyGraphics", targets: ["TypographyGraphics"]),
        .executable(name: "typography-atlas", targets: ["TypographyAtlas"])
    ],
    targets: [
        .target(name: "TypographyGraphics"),
        .executableTarget(name: "TypographyAtlas", dependencies: ["TypographyGraphics"]),
        .testTarget(name: "TypographyGraphicsTests", dependencies: ["TypographyGraphics"])
    ]
)
