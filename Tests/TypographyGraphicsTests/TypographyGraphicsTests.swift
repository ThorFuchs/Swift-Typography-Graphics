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
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]), finish: .plain)
        let request = SpecimenRequest(profile: .glyphGrid,
                                      data: .init(font: identity, scalars: ["U+0041", "U+0061", "U+0020", "U+0042"]))
        let svg = try engine.render(request)
        XCTAssertEqual(svg, try engine.render(request))
        for needle in ["<path", "Unmapped", "Not inspected", "Empty glyph", "Test &amp; Outline", "U+0041"] {
            XCTAssertTrue(svg.contains(needle), needle)
        }
    }

    func testIdentityProfiles() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]), finish: .plain)
        for p in [SpecimenProfile.fontCard, .alphabet, .numerals] {
            let svg = try engine.render(.init(profile: p, data: .init(font: identity, scalars: ["U+0041"])))
            XCTAssertTrue(svg.contains("<path"), p.rawValue)
        }
    }

    func testAnatomyAndComparison() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity), makeFont(other)]), finish: .plain)
        let anatomy = try engine.render(.init(profile: .glyphAnatomy, data: .init(font: identity, glyph: "U+0041")))
        XCTAssertTrue(anatomy.contains("baseline 0.000"))
        XCTAssertTrue(anatomy.contains("U+0041"))
        XCTAssertTrue(anatomy.contains("Advance 600.000"))
        XCTAssertTrue(anatomy.contains("cap height 700.000"))
        let svg = try engine.render(.init(profile: .familyGrid, data: .init(fonts: [identity, other], scalars: ["U+0041"])))
        XCTAssertEqual(svg.components(separatedBy: "<path ").count - 1, 2)
        XCTAssertTrue(svg.contains("equal em"))
    }

    func testFailClosed() throws {
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]), finish: .plain)
        XCTAssertThrowsError(try engine.render(.init(profile: .axisMatrix, data: .init(font: identity)))) {
            XCTAssertEqual($0 as? TypographyError, .invalidRequest("Variable face and sample required."))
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

extension TypographyGraphicsTests {
    private func shapedFont(_ ref: FontReference, family: String = "Test & Outline", style: String = "Proof") throws -> FontSnapshot {
        let base = makeFont(ref)
        let g = base.glyphs[0]
        let samples = [TextSample(kind: .preset, value: "sample.pangram.en"),
                       TextSample(kind: .preset, value: "sample.mixed-case"),
                       TextSample(kind: .text, value: "AV")]
        let runs = try samples.map { sample in
            ShapedRun(key: try sample.resolved(), backend: "synthetic test witness",
                      glyphs: [
                        PositionedGlyph(glyphID: 1, cluster: 0, xAdvance: 500, bounds: g.bounds, outline: g.outline),
                        PositionedGlyph(glyphID: 1, cluster: 1, xAdvance: 600, xOffset: -25, bounds: g.bounds, outline: g.outline)
                      ])
        }
        return FontSnapshot(version: 2, identity: ref, family: family, style: style,
                            unitsPerEm: 1000, ascender: 800, descender: -200,
                            xHeight: 450, capHeight: 700, inspectedScalars: base.inspectedScalars,
                            glyphs: base.glyphs, shapedRuns: runs)
    }

    func testTY01RegistryAndAllShapedProfiles() throws {
        XCTAssertEqual(SpecimenProfile.allCases.filter(\.hasTY01Renderer).count, 11)
        let font = try shapedFont(identity), cut = try shapedFont(other, style: "Bold")
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([font, cut]), finish: .plain)
        let sample = TextSample(kind: .text, value: "AV")
        let requests: [SpecimenRequest] = [
            .init(profile: .fontCard, data: .init(font: identity, sample: sample)),
            .init(profile: .pangram, data: .init(font: identity)),
            .init(profile: .familyGrid, data: .init(fonts: [identity, other], sample: sample)),
            .init(profile: .faceGrid, data: .init(fonts: [identity, other], sample: sample)),
            .init(profile: .superfamily, data: .init(fonts: [identity, other], sample: sample, superfamily: "Test group")),
            .init(profile: .waterfall, data: .init(font: identity, sample: sample, sizes: [16, 32, 64])),
            .init(profile: .typeScale, data: .init(roles: [
                TypeRole(role: "display", font: identity, size: 96, sample: sample, lineHeight: 120),
                TypeRole(role: "caption", font: other, size: 24, sample: sample)
            ]))
        ]
        for request in requests {
            let svg = try engine.render(request)
            XCTAssertTrue(svg.contains("Positioned glyph outlines"), request.profile.rawValue)
            XCTAssertFalse(svg.contains("<text>AV</text>"))
            XCTAssertTrue(svg.contains("<path "))
            XCTAssertEqual(svg, try engine.render(request))
        }
        let waterfall = try engine.render(requests[5])
        XCTAssertEqual(waterfall.components(separatedBy: "<path ").count - 1, 6)
        XCTAssertEqual(waterfall.components(separatedBy: "32.000 px").count - 1, 1)
        let roles = try engine.render(requests[6])
        XCTAssertTrue(roles.contains("line 120.000 px"))
    }

    func testShapingFailClosed() throws {
        let font = try shapedFont(identity)
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([font, try shapedFont(other, family: "Different")]), finish: .plain)
        let sample = TextSample(kind: .text, value: "AV")
        let missing = TextSample(kind: .text, value: "VA")
        XCTAssertThrowsError(try engine.render(.init(profile: .pangram, data: .init(font: identity, sample: missing))))
        XCTAssertThrowsError(try engine.render(.init(profile: .waterfall, data: .init(font: identity, sample: sample, sizes: [64, 32]))))
        XCTAssertThrowsError(try engine.render(.init(profile: .faceGrid, data: .init(fonts: [identity, other], sample: sample))))
        XCTAssertThrowsError(try engine.render(.init(profile: .superfamily, data: .init(fonts: [identity, other], sample: sample))))
        XCTAssertThrowsError(try TextSample(kind: .text, value: "A\nB").resolved())
        XCTAssertThrowsError(try TextSample(kind: .text, value: "💡").resolved())
        XCTAssertThrowsError(try TextSample(kind: .preset, value: "unknown").resolved())
        let composed = try TextSample(kind: .text, value: "é").resolved()
        let decomposed = try TextSample(kind: .text, value: "e\u{301}").resolved()
        XCTAssertFalse(composed.matches(decomposed))
    }
}

extension TypographyGraphicsTests {
    private func atlasFont(_ ref: FontReference, block: UnicodeBlock) -> FontSnapshot {
        let base = makeFont(ref)
        let glyphs = base.glyphs.filter { g in block.isEligible((try? ScalarCode.parse(g.scalar)) ?? UInt32.max) }
        return FontSnapshot(version: 3, identity: ref, family: base.family, style: base.style,
                            unitsPerEm: 1000, ascender: 800, descender: -200, xHeight: 450, capHeight: 700,
                            inspectedScalars: block.eligibleScalars, glyphs: glyphs,
                            unicodeVersion: UnicodeRepertoire.version,
                            blockCoverage: [.init(block: block.id, mapped: glyphs.map(\.scalar))])
    }

    func testTY02RegistryAndFrozenDenominators() throws {
        XCTAssertEqual(SpecimenProfile.allCases.filter(\.hasTY02Renderer).count, 15)
        XCTAssertEqual(UnicodeRepertoire.blocks.count, 24)
        XCTAssertEqual(UnicodeRepertoire.version, "15.0.0")
        let latin = try UnicodeRepertoire.block("basic-latin")
        XCTAssertEqual(latin.denominator, 95)
        XCTAssertTrue(latin.isNonprinting(0))
        XCTAssertTrue(latin.isEligible(32))
        XCTAssertFalse(latin.isEligible(127))
        let greek = try UnicodeRepertoire.block("greek-and-coptic")
        XCTAssertFalse(greek.isEligible(0x378))
        XCTAssertFalse(greek.isNonprinting(0x378))
        XCTAssertEqual(try greek.page(2, rows: 4), 0x3B0...0x3EF)
        XCTAssertEqual(try greek.page(3, rows: 4), 0x3F0...0x3FF)
        XCTAssertThrowsError(try greek.page(4, rows: 4))
        XCTAssertThrowsError(try UnicodeRepertoire.block("not-a-block"))
    }

    func testAtlasAndCoverageFailClosed() throws {
        let block = try UnicodeRepertoire.block("basic-latin")
        let font = atlasFont(identity, block: block)
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([font]), finish: .plain)
        let d = SpecimenData(font: identity, block: block.id, unicodeVersion: UnicodeRepertoire.version)
        let request = SpecimenRequest(profile: .unicodeBlock, data: d)
        let svg = try engine.render(request)
        XCTAssertEqual(svg, try engine.render(request))
        XCTAssertEqual(svg.components(separatedBy: "data-codepoint=").count - 1, 128)
        for state in ["mapped", "empty", "missing", "excluded"] { XCTAssertTrue(svg.contains("data-state=\"\(state)\"")) }
        XCTAssertTrue(svg.contains("2/95 eligible page positions mapped"))
        let coverage = try engine.render(.init(profile: .coverageMatrix,
            data: .init(fonts: [identity], blocks: [block.id], unicodeVersion: UnicodeRepertoire.version)))
        XCTAssertTrue(coverage.contains("data-mapped=\"2\" data-eligible=\"95\""))
        XCTAssertTrue(coverage.contains("2.1%"))
        XCTAssertThrowsError(try engine.render(.init(profile: .coverageMatrix,
            data: .init(fonts: [identity], blocks: ["arrows"], unicodeVersion: UnicodeRepertoire.version))))
        XCTAssertThrowsError(try engine.render(.init(profile: .unicodeBlock, data: d, properties: .init(page: 2))))
        XCTAssertThrowsError(try engine.render(.init(profile: .unicodeBlock, data: .init(font: identity, block: block.id, unicodeVersion: "17.0.0"))))
        let incomplete = TypographyRenderer(provider: try SnapshotFontProvider([makeFont(identity)]), finish: .plain)
        XCTAssertThrowsError(try incomplete.render(request))
        XCTAssertThrowsError(try incomplete.render(.init(profile: .glyphGrid, data: .init(font: identity, probe: "astronomy"))))
        XCTAssertThrowsError(try engine.render(.init(profile: .fontCard, data: .init(font: identity, block: block.id))))
        XCTAssertThrowsError(try engine.render(.init(profile: .unicodeBlock, data: d, properties: .init(showHandles: true))))
    }

    func testCoverageSnapshotConsistency() throws {
        let invalid = FontSnapshot(version: 3, identity: identity, family: "Test", style: "Regular",
            unitsPerEm: 1000, ascender: 800, descender: -200, inspectedScalars: ["U+0041"],
            glyphs: [], unicodeVersion: UnicodeRepertoire.version,
            blockCoverage: [.init(block: "basic-latin", mapped: ["U+0041"])])
        XCTAssertThrowsError(try invalid.validate())
        let outOfRange = FontSnapshot(version: 3, identity: identity, family: "Test", style: "Regular",
            unitsPerEm: 1000, ascender: 800, descender: -200, inspectedScalars: [], glyphs: [],
            unicodeVersion: UnicodeRepertoire.version, blockCoverage: [.init(block: "basic-latin", mapped: ["U+0000"])])
        XCTAssertThrowsError(try outOfRange.validate())
    }

    func testGeometryActualControlsAndProportions() throws {
        let curve = SnapshotGlyph(scalar: "U+0041", glyphID: 1, advance: 620,
            bounds: .init(minX: 0, minY: 0, maxX: 600, maxY: 700),
            outline: [.init(.move, [.init(0,0)]), .init(.quadratic, [.init(300,1400), .init(600,0)]), .init(.close)])
        let a = FontSnapshot(identity: identity, family: "Curve", style: "Regular", unitsPerEm: 1000,
            ascender: 800, descender: -200, xHeight: 450, capHeight: 700, inspectedScalars: ["U+0041"], glyphs: [curve])
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([a, makeFont(other)]), finish: .plain)
        let outline = try engine.render(.init(profile: .outlinePoints, data: .init(font: identity, glyph: "U+0041")))
        XCTAssertTrue(outline.contains("1 control occurrences"))
        XCTAssertEqual(outline.components(separatedBy: "<circle ").count - 1, 2)
        XCTAssertEqual(outline.components(separatedBy: "stroke-dasharray=").count - 1, 2)
        XCTAssertTrue(outline.contains("Q 300.000 1400.000 600.000 0.000"))
        let without = try engine.render(.init(profile: .outlinePoints, data: .init(font: identity, glyph: "U+0041"), properties: .init(showHandles: false)))
        XCTAssertFalse(without.contains("stroke-dasharray="))
        for mode in ProportionNormalization.allCases {
            let comparison = try engine.render(.init(profile: .proportions,
                data: .init(fonts: [identity, other], glyph: "U+0041"),
                properties: .init(emSize: 140, normalization: mode)))
            XCTAssertTrue(comparison.contains(mode.rawValue))
            XCTAssertEqual(comparison.components(separatedBy: "<path ").count - 1, 2)
            if mode == .inkHeight { XCTAssertEqual(comparison.components(separatedBy: "× 140.000 px").count - 1, 2) }
        }
        XCTAssertThrowsError(try engine.render(.init(profile: .proportions,
            data: .init(fonts: [identity, other], glyph: "U+0061"))))
    }
}

extension TypographyGraphicsTests {
    func testTY03RegistryAndFeatureKey() throws {
        XCTAssertEqual(SpecimenProfile.allCases.filter(\.hasTY03Renderer).count, 21)
        XCTAssertEqual(SpecimenProfile.allCases.filter(\.hasTY04Renderer).count, 24)
        XCTAssertEqual(SpecimenProfile.allCases.filter(\.hasTY05Renderer).count, 25)
        let sample = TextSample(kind: .text, value: "AV")
        let sorted = try sample.resolved(features: [.init("kern",1),.init("liga",0)])
        let reversed = try sample.resolved(features: [.init("liga",0),.init("kern",1)])
        XCTAssertTrue(sorted.matches(reversed))
        XCTAssertFalse(sorted.matches(try sample.resolved(features: [.init("kern",0),.init("liga",0)])))
        XCTAssertFalse(sorted.matches(try sample.resolved()))
        XCTAssertThrowsError(try sample.resolved(features: [.init("kern",0),.init("kern",1)]))
        XCTAssertThrowsError(try sample.resolved(features: [.init("bad",1)]))
        XCTAssertThrowsError(try sample.resolved(features: [.init("kern",-1)]))
        XCTAssertThrowsError(try ShapingKey(text:"AV",language:"en",script:"Latn",features:[.init("liga",0),.init("kern",1)]).validate())
    }

    private func featureFont(_ ref: FontReference, unchanged: Bool = false, version: Int = 4) throws -> FontSnapshot {
        let base = makeFont(ref), g = base.glyphs[0]
        let sample = TextSample(kind: .text, value: "AV")
        let runs = try [0,1].map { v in
            ShapedRun(key: try sample.resolved(features: [.init("kern",v)]), backend: "synthetic feature witness",
                      glyphs: [
                        PositionedGlyph(glyphID: 1, cluster: 0, xAdvance: v == 0 || unchanged ? 600 : 500, bounds: g.bounds, outline: g.outline),
                        PositionedGlyph(glyphID: 1, cluster: 1, xAdvance: 600, bounds: g.bounds, outline: g.outline)
                      ])
        }
        return FontSnapshot(version: version, identity: ref, family: base.family, style: base.style,
                            unitsPerEm: 1000, ascender: 800, descender: -200, inspectedScalars: base.inspectedScalars,
                            glyphs: base.glyphs, shapedRuns: runs,
                            layoutFeatures: version == 4 ? .init(gsub: [], gpos: ["kern"], legacyKern: false) : nil)
    }

    func testSpacingAndActualFeatureResult() throws {
        let font = try featureFont(identity)
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([font]), finish: .plain)
        let spacing = try engine.render(.init(profile: .spacing, data: .init(font: identity, scalars: ["U+0041","U+0020"])))
        XCTAssertTrue(spacing.contains("data-advance=\"600.000\""))
        XCTAssertTrue(spacing.contains("Mapped without ink bounds"))
        XCTAssertTrue(spacing.contains("Left bearing  0.000"))
        let sample = TextSample(kind: .text, value: "AV")
        let req = SpecimenRequest(profile: .kerningPairs, data: .init(font: identity, samples: [sample]))
        let svg = try engine.render(req)
        XCTAssertEqual(svg, try engine.render(req))
        XCTAssertTrue(svg.contains("data-advance=\"1200.000\""))
        XCTAssertTrue(svg.contains("data-advance=\"1100.000\""))
        XCTAssertTrue(svg.contains("Delta -100.000 font units"))
        XCTAssertTrue(svg.contains("Position changed"))
        XCTAssertTrue(svg.contains("kern=1"))
        let unchanged = TypographyRenderer(provider: try SnapshotFontProvider([featureFont(identity, unchanged: true)]), finish: .plain)
        XCTAssertTrue(try unchanged.render(req).contains("No observed difference"))
        let custom = SpecimenRequest(profile: .featureProof, data: .init(font: identity, sample: sample, trials: [
            .init(label:"Disabled",features:[.init("kern",0)]),
            .init(label:"Enabled",features:[.init("kern",1)])]))
        XCTAssertTrue(try engine.render(custom).contains("OpenType feature proof"))
    }

    func testTY03FailsClosed() throws {
        let font = try featureFont(identity)
        let engine = TypographyRenderer(provider: try SnapshotFontProvider([font]), finish: .plain)
        let sample = TextSample(kind: .text, value: "AV")
        XCTAssertThrowsError(try featureFont(identity, version: 2).validate())
        XCTAssertThrowsError(try engine.render(.init(profile: .kerningPairs, data: .init(font: identity, samples: [.init(kind: .text, value: "ABC")]))))
        XCTAssertThrowsError(try engine.render(.init(profile: .kerningPairs, data: .init(font: identity, samples: [.init(kind: .text, value: "WA")]))))
        XCTAssertThrowsError(try engine.render(.init(profile: .diacritics, data: .init(font: identity, samples: [sample]))))
        XCTAssertThrowsError(try engine.render(.init(profile: .featureProof, data: .init(font: identity, sample: sample, trials: [
            .init(label:"a",features:[.init("kern",0)]),.init(label:"b",features:[.init("kern",0)])]))))
        XCTAssertThrowsError(try engine.render(.init(profile: .fontCard, data: .init(font: identity, samples: [sample]))))
        XCTAssertThrowsError(try SpecimenRequest.decodeJSON(Data(#"{"profile":"typography.shaping.feature-proof","data":{"trials":[{"label":"A","features":[{"tag":"kern","value":1,"extra":false}]}]},"properties":{}}"#.utf8)))
    }
}

extension TypographyGraphicsTests {
    func testVariableEvidenceAndExactSelection() throws {
        let sample = TextSample(kind: .text,value:"A")
        let key = try sample.resolved()
        let glyph = makeFont(identity).glyphs[0]
        let axis = FontAxis(tag:"wght",name:"Weight",minimum:100,defaultValue:400,maximum:900)
        let coordinates = [AxisCoordinate(tag:"wght",value:400)]
        let heavy = [AxisCoordinate(tag:"wght",value:900)]
        let run = ShapedRun(key:key,backend:"Synthetic test only",glyphs:[
            .init(glyphID:1,cluster:0,xAdvance:600,bounds:glyph.bounds,outline:glyph.outline)])
        let inv = VariationEvidence(axes:[axis],instances:[.init(index:0,name:"Regular",coordinates:coordinates)],
                                    runs:[.init(coordinates:coordinates,run:run),.init(coordinates:heavy,run:run)])
        let font = FontSnapshot(version:5,identity:identity,family:"Test",style:"Variable",unitsPerEm:1000,ascender:800,descender:-200,inspectedScalars:[],glyphs:[],variation:inv)
        let renderer = TypographyRenderer(provider:try SnapshotFontProvider([font]), finish: .plain)
        let req = SpecimenRequest(profile:.axisStrip,data:.init(font:identity,sample:sample,x:.init(tag:"wght",values:[400,900])))
        let svg = try renderer.render(req)
        XCTAssertEqual(svg,try renderer.render(req))
        XCTAssertTrue(svg.contains("wght 900"))
        XCTAssertThrowsError(try renderer.render(.init(profile:.axisStrip,data:.init(font:identity,sample:sample,x:.init(tag:"wght",values:[100,400])))))
        XCTAssertThrowsError(try renderer.render(.init(profile:.axisStrip,data:.init(font:identity,sample:sample,x:.init(tag:"wght",values:[400,901])))))
        XCTAssertThrowsError(try renderer.render(.init(profile:.axisMatrix,data:.init(font:identity,sample:sample,x:.init(tag:"wght",values:[400,900]),y:.init(tag:"wght",values:[100,400])))))
        XCTAssertTrue(try renderer.render(.init(profile:.namedInstances,data:.init(font:identity,sample:sample))).contains("Regular"))
    }

    func testColorEvidenceNoFallback() throws {
        let ref = FontReference(ref:"emoji.openmoji",sha256:"8376fee074649ece235faba0d157d851f3d93632f0540ad1165feba1aba9ba37")
        let glyph = makeFont(identity).glyphs[0]
        let entry = EmojiEntry(sequence:["U+1F600"],label:"Synthetic test color",glyphID:1,layers:[
            .init(rgba:[255,0,0,255],bounds:glyph.bounds!,outline:glyph.outline),
            .init(rgba:[0,0,255,128],bounds:glyph.bounds!,outline:glyph.outline)])
        let missing = EmojiEntry(sequence:["U+1F601"],label:"Synthetic missing",glyphID:nil,layers:[])
        let proof = EmojiEvidence(group:"smileys-emotion",version:"17.0.0",page:1,pageSize:2,total:2,entries:[entry,missing])
        let font = FontSnapshot(version:6,identity:ref,family:"Synthetic",style:"Test",unitsPerEm:1000,ascender:800,descender:-200,
                                inspectedScalars:[],glyphs:[],emoji:proof)
        let renderer = TypographyRenderer(provider:try SnapshotFontProvider([font]), finish: .plain)
        let req = SpecimenRequest(profile:.emojiAtlas,data:.init(font:ref,emojiGroup:"smileys-emotion",emojiVersion:"17.0.0"),properties:.init(pageSize:2))
        let svg = try renderer.render(req)
        XCTAssertTrue(svg.contains("fill=\"#ff0000\""))
        XCTAssertTrue(svg.contains("fill=\"#0000ff\""))
        XCTAssertTrue(svg.contains("fill-opacity=\"0.502\""))
        XCTAssertTrue(svg.contains("Unsupported sequence"))
        XCTAssertTrue(svg.contains("<title>Synthetic test color — U+1F600</title>"))
        XCTAssertThrowsError(try renderer.render(.init(profile:.emojiAtlas,data:req.data,properties:.init(page:2,pageSize:2))))
    }
}
