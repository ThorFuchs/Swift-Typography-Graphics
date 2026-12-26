import DiagramKit
import Foundation
import TypographyDiagrams
import TypographyGraphics
import XCTest

/// `DiagramRequest.style`: every specimen in the colors of the document.
final class DocumentStyleTests: XCTestCase {
    static let styles = [
        DiagramStyle(ink: DiagramColor(hex: "#3B0A45"), background: DiagramColor(hex: "#FFF4D6"), lineColor: DiagramColor(hex: "#A0522D"),
                     accent: DiagramColor(hex: "#C2185B"), palette: ["#C2185B", "#5D4037"].compactMap { DiagramColor(hex: $0) }),
        DiagramStyle(ink: DiagramColor(hex: "#F0F0F4"), background: DiagramColor(hex: "#1C1C1E"), accent: DiagramColor(hex: "#0091FF"),
                     palette: ["#0091FF", "#30D158"].compactMap { DiagramColor(hex: $0) }),
    ]

    static func colors(_ svg: String) -> Set<String> {
        Set(svg.matches(of: /(?:fill|stroke)="(#[0-9A-Fa-f]{6})"/).map { $0.output.1.lowercased() })
    }

    /// No example keeps a color of the light sheet, and its scene can still be read for the PDF.
    func testEveryExampleTakesTheStyle() throws {
        let options = TypographyDiagramOptions(provider: try NativeFontProvider.bundled(), providerVersion: "native")
        let pictures = ProcessInfo.processInfo.environment["TYPOGRAPHY_STYLE_PICTURES"].map { URL(fileURLWithPath: $0) }
        for example in try CatalogTests.manifest().types.flatMap(\.examples) {
            let source = try String(contentsOf: CatalogTests.folder.appendingPathComponent(example.file), encoding: .utf8)
            func draw(_ style: DiagramStyle?) throws -> TypographyDrawing {
                try TypographyDiagramEngine.drawing(for: DiagramRequest(language: .typography, source: source, style: style), options: options)
            }
            let plain = try draw(nil)
            XCTAssertEqual(try draw(DiagramStyle()).svg, plain.svg, example.file)
            for (i, style) in Self.styles.enumerated() {
                let styled = try draw(style)
                XCTAssertEqual(Self.colors(styled.svg).intersection(Self.colors(plain.svg)), [], example.file)
                XCTAssertTrue(styled.svg.contains(style.background!.hex.lowercased()), example.file)
                if let pictures {
                    let name = example.file.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ".typography.json", with: "-\(i).svg")
                    try styled.svg.write(to: pictures.appendingPathComponent(name), atomically: true, encoding: .utf8)
                }
            }
        }
    }
}
