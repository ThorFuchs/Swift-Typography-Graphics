// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Swift-Typography-Graphics",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TypographyGraphics", targets: ["TypographyGraphics"]),
        .executable(name: "typography-atlas", targets: ["TypographyAtlas"])
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", from: "0.1.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", from: "0.2.0"),
    ],
    targets: [
        .target(name: "TypographyGraphics", dependencies: [
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        ]),
        .executableTarget(name: "TypographyAtlas", dependencies: ["TypographyGraphics"]),
        .testTarget(name: "TypographyGraphicsTests", dependencies: ["TypographyGraphics"])
    ]
)
