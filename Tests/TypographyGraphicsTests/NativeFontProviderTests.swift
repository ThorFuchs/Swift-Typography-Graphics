import Foundation
import XCTest
import TypographyGraphics

/// The native provider through the public TypographyGraphics surface only.
final class NativeFontProviderTests: XCTestCase {
    let sans = FontReference(ref: "sans.source", sha256: "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6")
    let mono = FontReference(ref: "mono.default", sha256: "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1")

    func testExactFaceGeometryInFontUnits() throws {
        let provider = try NativeFontProvider.bundled()
        let snapshot = try provider.snapshot(for: sans, scalars: ["U+0067", "U+0020", "U+4E00"])
        XCTAssertEqual(snapshot.identity, sans)
        XCTAssertEqual([snapshot.family, snapshot.style], ["Source Sans 3", "Regular"])
        XCTAssertEqual(snapshot.unitsPerEm, 1000)
        XCTAssertEqual(snapshot.xHeight, 486)
        XCTAssertEqual(snapshot.inspectedScalars, ["U+0067", "U+0020", "U+4E00"])
        // U+4E00 is inspected but unmapped: no glyph, never another face.
        XCTAssertEqual(snapshot.glyphs.map(\.scalar), ["U+0067", "U+0020"])
        let g = snapshot.glyphs[0]
        XCTAssertEqual(g.glyphID, 34)
        XCTAssertEqual(g.advance, 504)
        XCTAssertEqual(g.bounds, FontBounds(minX: 45, minY: -224, maxX: 492, maxY: 498))
        XCTAssertEqual(g.outline.first?.kind, .move)
        XCTAssertEqual(g.outline.last?.kind, .close)
        XCTAssertNil(snapshot.glyphs[1].bounds)
        XCTAssertTrue(snapshot.glyphs[1].outline.isEmpty)
        XCTAssertEqual(try provider.snapshot(for: mono, scalars: ["U+0067"]).glyphs.first?.advance, 1200)
    }

    func testWrongIdentityAndMissingScalarsFail() throws {
        let provider = try NativeFontProvider.bundled()
        let wrong = FontReference(ref: "sans.source", sha256: mono.sha256)
        XCTAssertThrowsError(try provider.snapshot(for: wrong, scalars: ["U+0067"])) {
            XCTAssertEqual($0 as? TypographyError, .fontIdentityMismatch("sans.source"))
        }
        let unknown = FontReference(ref: "sans.nope", sha256: sans.sha256)
        XCTAssertThrowsError(try provider.snapshot(for: unknown, scalars: ["U+0067"])) {
            guard case .fontUnavailable? = $0 as? TypographyError else { return XCTFail("\($0)") }
        }
        // The family ID is not a selector unless the provider is told so.
        let byID = FontReference(ref: "source-sans-3", sha256: sans.sha256)
        XCTAssertThrowsError(try provider.snapshot(for: byID, scalars: ["U+0067"]))
        XCTAssertEqual(try NativeFontProvider.bundled(namespace: .familyID).snapshot(for: byID, scalars: ["U+0067"]).glyphs.count, 1)
        XCTAssertThrowsError(try provider.snapshot(for: sans)) {
            guard case .invalidSnapshot? = $0 as? TypographyError else { return XCTFail("\($0)") }
        }
    }

    func testRendererDrawsAnatomyNatively() throws {
        let json = #"{"profile":"typography.geometry.glyph-anatomy","data":{"font":{"ref":"sans.source","sha256":"08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6","faceIndex":0},"glyph":"U+0067"},"properties":{"emSize":320,"showCodepoints":true}}"#
        let svg = try TypographyRenderer(provider: NativeFontProvider.bundled()).render(SpecimenRequest.decodeJSON(Data(json.utf8)))
        XCTAssertTrue(svg.hasPrefix("<svg") || svg.hasPrefix("<?xml"))
        XCTAssertTrue(svg.contains("Source Sans 3"))
    }

    func testDefaultFeatureRunsInFontUnits() throws {
        let provider = try NativeFontProvider.bundled()
        let key = try TextSample(kind: .text, value: "AV é").resolved()
        let snapshot = try provider.snapshot(for: sans, evidence: FontEvidence(runs: [key]))
        XCTAssertEqual(snapshot.version, 2)
        XCTAssertTrue(snapshot.glyphs.isEmpty)
        let run = try XCTUnwrap(snapshot.shapedRuns?.first)
        XCTAssertTrue(run.backend.hasPrefix("Swift-Typography "))
        // UTF-8 clusters; the pair A V is kerned below its nominal advance of 544.
        XCTAssertEqual(run.glyphs.map(\.cluster), [0, 1, 2, 3])
        XCTAssertLessThan(run.glyphs[0].xAdvance, 544)
        XCTAssertNil(run.glyphs[2].bounds)
        XCTAssertFalse(run.glyphs[3].outline.isEmpty)
    }

    func testRunsTheNativeProviderCannotShapeAreRefused() throws {
        let provider = try NativeFontProvider.bundled()
        let refused = [
            // Swift-Typography would shape German as English.
            try TextSample(kind: .preset, value: "sample.pangram.de").resolved(),
            try TextSample(kind: .text, value: "AV").resolved(features: [FeatureSetting("kern", 0)]),
        ]
        for key in refused {
            XCTAssertThrowsError(try provider.snapshot(for: sans, evidence: FontEvidence(runs: [key])), key.text) {
                guard case .shapedRunUnavailable? = $0 as? TypographyError else { return XCTFail("\($0)") }
            }
        }
    }

    /// Swift-Typography 0.3.2 accepts the euro sign in Latin runs; before, this sample was refused.
    func testFinancialSampleIsShaped() throws {
        let key = try TextSample(kind: .preset, value: "sample.financial").resolved()
        let snapshot = try NativeFontProvider.bundled().snapshot(for: sans, evidence: FontEvidence(runs: [key]))
        let run = try XCTUnwrap(snapshot.shapedRuns?.first)
        XCTAssertEqual(run.glyphs.count, key.text.unicodeScalars.count)
        XCTAssertFalse(run.glyphs.contains { $0.glyphID == 0 })
        XCTAssertFalse(try XCTUnwrap(run.glyphs.first).outline.isEmpty)
    }

    func testBlockInventoryIsComplete() throws {
        let snapshot = try NativeFontProvider.bundled().snapshot(
            for: mono, evidence: FontEvidence(scalars: ["U+2500"], blocks: ["basic-latin", "greek-extended", "box-drawing"]))
        XCTAssertEqual(snapshot.version, 3)
        XCTAssertEqual(snapshot.unicodeVersion, UnicodeRepertoire.version)
        XCTAssertEqual(snapshot.blockCoverage?.map(\.mapped.count), [95, 0, 128])
    }

    func testRendererDrawsASuperfamilyNatively() throws {
        let request = SpecimenRequest(profile: .superfamily, data: SpecimenData(
            fonts: [sans, mono], sample: TextSample(kind: .preset, value: "sample.mixed-case"), superfamily: "Gallery"))
        let svg = try TypographyRenderer(provider: NativeFontProvider.bundled()).render(request)
        XCTAssertTrue(svg.contains("Superfamily / Gallery"))
        XCTAssertTrue(svg.contains("Cascadia Mono"))
    }
}
