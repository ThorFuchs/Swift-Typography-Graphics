import Foundation
import XCTest
@testable import TypographyGraphics

final class TypographyGraphicsTests: XCTestCase {
    let identity = FontReference(ref: "fixture.geometry", sha256: String(repeating: "a", count: 64))
    let other = FontReference(ref: "fixture.second", sha256: String(repeating: "b", count: 64))

    func makeFont(_ ref: FontReference) -> FontSnapshot {
        // Deliberately synthetic metric/path witness; not a real typeface.
        FontSnapshot(identity: ref, family: "Test & Outline", style: "Proof", unitsPerEm: 1000,
                     ascender: 800, descender: -200, xHeight: 450, capHeight: 700,
                     inspectedScalars: ["U+0041", "U+0061", "U+0020", "U+03A9"],
                     glyphs: [
                        SnapshotGlyph(scalar: "U+0041", glyphID: 1, advance: 600,
                                      bounds: FontBounds(minX: 0, minY: 0, maxX: 600, maxY: 700),
                                      outline: [.init(.move, [.init(0, 0)]), .init(.line, [.init(300, 700)]),
                                                .init(.line, [.init(600, 0)]), .init(.close)]),
                        SnapshotGlyph(scalar: "U+0020", glyphID: 2, advance: 250, bounds: nil, outline: [])
                     ])
    }

    func testRegistry() {
        let all = SpecimenProfile.allCases
        XCTAssertEqual(all.count, 25)
        XCTAssertEqual(Set(all.map(\.rawValue)).count, 25)
        XCTAssertEqual(Set(all.map(\.family)).count, 6)
        XCTAssertEqual(all.filter(\.hasR0Renderer).count, 6)
    }

    func testScalarBoundaries() throws {
        for code in ["U+0000", "U+D7FF", "U+E000", "U+10000", "U+10FFFF"] {
            XCTAssertNoThrow(try ScalarCode.parse(code))
        }
        for code in ["U+D800", "U+110000", "U+000041", "U+006a", "U+41"] {
            XCTAssertThrowsError(try ScalarCode.parse(code))
        }
    }

    func testGridStatesAndDeterminism() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]))
        let request = SpecimenRequest(profile: .glyphGrid,
                                      data: .init(font: identity, scalars: ["U+0041", "U+0061", "U+0020", "U+0042"]))
        let svg = try engine.render(request)
        XCTAssertEqual(svg, try engine.render(request))
        for needle in ["<path", "Unmapped", "Not inspected", "Empty glyph", "Test &amp; Outline", "U+0041"] {
            XCTAssertTrue(svg.contains(needle), needle)
        }
    }

    func testIdentityProfiles() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]))
        for p in [SpecimenProfile.fontCard, .alphabet, .numerals] {
            let svg = try engine.render(.init(profile: p, data: .init(font: identity, scalars: ["U+0041"])))
            XCTAssertTrue(svg.contains("<path"), p.rawValue)
        }
    }

    func testAnatomyAndComparison() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity), makeFont(other)]))
        let anatomy = try engine.render(.init(profile: .glyphAnatomy, data: .init(font: identity, glyph: "U+0041")))
        XCTAssertTrue(anatomy.contains("baseline 0.000"))
        XCTAssertTrue(anatomy.contains("Advance 600.000"))
        XCTAssertTrue(anatomy.contains("cap height 700.000"))
        let svg = try engine.render(.init(profile: .familyGrid, data: .init(fonts: [identity, other], scalars: ["U+0041"])))
        XCTAssertEqual(svg.components(separatedBy: "<path ").count - 1, 2)
        XCTAssertTrue(svg.contains("equal em"))
    }

    func testFailClosed() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]))
        XCTAssertThrowsError(try engine.render(.init(profile: .axisMatrix, data: .init(font: identity)))) {
            XCTAssertEqual($0 as? TypographyError, .profileNotImplemented(.axisMatrix))
        }
        let wrong = FontReference(ref: identity.ref, sha256: String(repeating: "c", count: 64))
        XCTAssertThrowsError(try engine.render(.init(profile: .fontCard, data: .init(font: wrong)))) {
            XCTAssertEqual($0 as? TypographyError, .fontIdentityMismatch(wrong.ref))
        }
        XCTAssertThrowsError(try engine.render(.init(profile: .glyphAnatomy, data: .init(font: identity, glyph: "U+0042"))))
        XCTAssertThrowsError(try engine.render(.init(profile: .glyphGrid, data: .init(font: identity, scalars: ["U+D800"]))))
        XCTAssertThrowsError(try engine.render(.init(profile: .glyphGrid, data: .init(font: identity, scalars: ["U+0041"]),
                                                    properties: .init(emSize: .infinity))))
        XCTAssertThrowsError(try SpecimenRequest.decodeJSON(Data(#"{"profile":"typography.identity.font-card","data":{},"properties":{},"unknown":1}"#.utf8)))
    }
}
