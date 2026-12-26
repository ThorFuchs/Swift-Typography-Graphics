import DiagramKit
import Foundation
import TypographyDiagrams
import TypographyGraphics
import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@MainActor
final class TypographyDiagramsTests: XCTestCase {
    static let identity = FontReference(ref: "fixture.geometry", sha256: String(repeating: "a", count: 64))

    /// Deliberately synthetic metric/path witness; not a real typeface.
    static func snapshot(_ ref: FontReference = identity) -> FontSnapshot {
        FontSnapshot(identity: ref, family: "Test & Outline", style: "Proof", unitsPerEm: 1000,
                     ascender: 800, descender: -200, xHeight: 450, capHeight: 700,
                     inspectedScalars: ["U+0041", "U+0061", "U+0020", "U+03A9"],
                     glyphs: [
                        SnapshotGlyph(scalar: "U+0041", glyphID: 1, advance: 600,
                                      bounds: FontBounds(minX: 0, minY: 0, maxX: 600, maxY: 700),
                                      outline: [.init(.move, [.init(0, 0)]), .init(.quadratic, [.init(150, 350), .init(300, 700)]),
                                                .init(.cubic, [.init(400, 500), .init(500, 300), .init(600, 0)]), .init(.close)]),
                        SnapshotGlyph(scalar: "U+0020", glyphID: 2, advance: 250, bounds: nil, outline: []),
                     ])
    }

    func options() throws -> TypographyDiagramOptions {
        try TypographyDiagramOptions(snapshots: [Self.snapshot()], providerVersion: "fixture-1")
    }

    func source(_ profile: String, data: String, properties: String = "{}") -> String {
        #"{"profile":"\#(profile)","data":\#(data),"properties":\#(properties)}"#
    }

    var face: String { #"{"ref":"fixture.geometry","sha256":"\#(String(repeating: "a", count: 64))","faceIndex":0}"# }

    func request(_ source: String, appearance: DiagramAppearance = .light, idPrefix: String? = nil,
                 style: DiagramStyle? = nil) -> DiagramRequest {
        DiagramRequest(language: .typography, source: source, appearance: appearance, idPrefix: idPrefix, style: style)
    }

    func drawError(_ request: DiagramRequest, options: TypographyDiagramOptions? = nil,
                   file: StaticString = #filePath, line: UInt = #line) throws -> DiagramError {
        let options = try options ?? self.options()
        do {
            _ = try TypographyDiagramEngine.drawing(for: request, options: options)
        } catch {
            return error
        }
        XCTFail("expected an error", file: file, line: line)
        return .engine("none")
    }

    // MARK: Registration

    func testRegistrationClaimsFenceAndCompoundSuffix() throws {
        let registry = try DiagramRegistry([TypographyDiagramEngine.registration(options: try options())])
        XCTAssertEqual(registry.language(forFence: "typography"), .typography)
        XCTAssertEqual(registry.language(forFileName: "Source-Sans-3-Grid.typography.json"), .typography)
        XCTAssertNil(registry.language(forFileName: "request.json"))
        let descriptor = try XCTUnwrap(registry.descriptor(for: .typography))
        XCTAssertEqual(descriptor.sourceFormat, .json)
        XCTAssertEqual(descriptor.upstreamVersion, "fixture-1")
        XCTAssertEqual(descriptor.engineVersion, "typography-graphics-0.4.1+fixture-1")
        XCTAssertEqual(descriptor.maximumSourceLength, 65_536)
        XCTAssertFalse(descriptor.supportsDarkAppearance)
        XCTAssertFalse(registry.isLoaded(.typography))
    }

    // MARK: Drawing

    func testDrawingIsTheRendererOutputWithProvenance() throws {
        let options = try options()
        let source = source("typography.repertoire.glyph-grid", data: #"{"font":\#(face),"scalars":["U+0041","U+0061","U+0020","U+03A9"]}"#)
        let drawing = try TypographyDiagramEngine.drawing(for: request(source), options: options)
        let direct = try TypographyRenderer(provider: options.provider).render(SpecimenRequest.decodeJSON(Data(source.utf8)))
        XCTAssertEqual(drawing.svg, direct)
        let plain = try TypographyDiagramEngine.drawing(for: request(source), options: options, finish: .plain).svg
        XCTAssertEqual(plain, try TypographyRenderer(provider: options.provider, finish: .plain).render(SpecimenRequest.decodeJSON(Data(source.utf8))))
        XCTAssertTrue(direct.contains("Inter,") && !plain.contains("Inter,"), "the refined finish is the default")
        XCTAssertEqual(drawing.provenance.faces, [Self.identity])
        XCTAssertEqual(drawing.provenance.profile, "typography.repertoire.glyph-grid")
        XCTAssertEqual(drawing.provenance.keywords.last, "face=fixture.geometry@\(String(repeating: "a", count: 64))#0")
        XCTAssertEqual(drawing.scene.title, "Test & Outline Proof")
        XCTAssertGreaterThan(drawing.scene.width, 0)
        let paths = drawing.scene.elements.filter { if case .path = $0 { true } else { false } }
        XCTAssertEqual(paths.count, 1)
        // The dark appearance is drawn for a light background, as the descriptor says.
        XCTAssertEqual(try TypographyDiagramEngine.drawing(for: request(source, appearance: .dark), options: options).svg, direct)
    }

    func testSceneReadsEveryElementTheRendererWrites() throws {
        let options = try options()
        let anatomy = try TypographyDiagramEngine.drawing(
            for: request(source("typography.geometry.glyph-anatomy", data: #"{"font":\#(face),"glyph":"U+0041"}"#,
                                properties: #"{"emSize":320}"#)), options: options, finish: .plain)
        var kinds = Set<String>()
        for element in anatomy.scene.elements {
            switch element {
            case .rect: kinds.insert("rect")
            case .line(_, _, _, _, _, let dashed): kinds.insert(dashed ? "dashed" : "line")
            case .circle: kinds.insert("circle")
            case .path(let segments, _, _, let sx, let sy, _, _):
                kinds.insert("path")
                XCTAssertEqual(sx, -sy)
                XCTAssertEqual(segments.first, .move(0, 0))
                XCTAssertEqual(segments.last, .close)
            case .text: kinds.insert("text")
            case .roundedRect, .label: XCTFail("belongs to the refined finish")
            }
        }
        XCTAssertTrue(kinds.isSuperset(of: ["rect", "line", "dashed", "path", "text"]), "\(kinds)")
        let outline = try TypographyDiagramEngine.drawing(
            for: request(source("typography.geometry.outline-points", data: #"{"font":\#(face),"glyph":"U+0041"}"#)), options: options, finish: .plain)
        XCTAssertTrue(outline.scene.elements.contains { if case .circle = $0 { true } else { false } })
    }

    func testSceneRejectsWhatItCannotDraw() {
        let head = ##"<svg xmlns="http://www.w3.org/2000/svg" width="10.000" height="10.000" viewBox="0 0 10.000 10.000" role="img"><title>t</title>"##
        XCTAssertNoThrow(try SpecimenScene(svg: head + ##"<rect width="100%" height="100%" fill="#fffcf6"/></svg>"## + "\n"))
        for body in [##"<image href="x.png"/>"##, ##"<rect x="0" y="0" width="1" height="1" fill="red" stroke="none"/>"##,
                     ##"<path d="M 0 0 A 1 1 0 0 0 1 1 Z" transform="translate(0 0) scale(1 -1)" fill="#000000" fill-rule="nonzero"/>"##,
                     ##"<path d="M 0 0 Z" transform="rotate(4)" fill="#000000" fill-rule="nonzero"/>"##,
                     ##"<text x="1" y="1" font-family="serif" font-size="12" fill="#000000">x</text>"##,
                     ##"<text x="1" y="1" font-family="sans-serif" font-size="12" fill="#000000">&nbsp;</text>"##,
                     ##"<line x1="0" y1="0" x2="1" y2="1" stroke="#000000" stroke-width="3"/>"##, "<g>"] {
            XCTAssertThrowsError(try SpecimenScene(svg: head + body + "</svg>"), body)
        }
    }

    /// Every SVG of the native studies (TY01–TY05, all 25 profiles) reads as a scene with one
    /// element per drawn tag. CI points `TYPOGRAPHY_STUDY_SVGS` at the study directories.
    func testEveryStudySVGReadsAsAScene() throws {
        guard let list = ProcessInfo.processInfo.environment["TYPOGRAPHY_STUDY_SVGS"] else {
            throw XCTSkip("Set TYPOGRAPHY_STUDY_SVGS to colon-separated study directories")
        }
        var count = 0
        for directory in list.split(separator: ":") {
            let url = URL(fileURLWithPath: String(directory))
            for name in try FileManager.default.contentsOfDirectory(atPath: url.path).sorted() where name.hasSuffix(".svg") {
                let svg = try String(contentsOf: url.appendingPathComponent(name), encoding: .utf8)
                let scene = try SpecimenScene(svg: svg)
                let tags = ["<rect ", "<line ", "<circle ", "<path ", "<text "].reduce(0) { $0 + svg.components(separatedBy: $1).count - 1 }
                XCTAssertEqual(scene.elements.count, tags, name)
                count += 1
            }
        }
        XCTAssertGreaterThan(count, 0)
    }

    // MARK: Failures

    func testFailuresAreDiagramErrors() throws {
        let grid = source("typography.repertoire.glyph-grid", data: #"{"font":\#(face),"scalars":["U+0041"]}"#)
        guard case .parse = try drawError(request("{")) else { return XCTFail("malformed JSON") }
        guard case .parse = try drawError(request(#"{"profile":"typography.repertoire.glyph-grid","data":{},"properties":{},"style":{}}"#)) else {
            return XCTFail("unknown key")
        }
        guard case .parse = try drawError(request(source("typography.nope", data: "{}"))) else { return XCTFail("unknown profile") }
        guard case .invalidOptions = try drawError(request(grid, style: DiagramStyle(fontSize: -1))) else {
            return XCTFail("style")
        }
        guard case .invalidOptions = try drawError(request(grid, idPrefix: "1x")) else { return XCTFail("idPrefix") }
        let missing = grid.replacingOccurrences(of: "fixture.geometry", with: "fixture.missing")
        guard case .invalidOptions(let absent) = try drawError(request(missing)), absent.contains("missing face fixture.missing") else {
            return XCTFail("missing face")
        }
        let changed = grid.replacingOccurrences(of: String(repeating: "a", count: 64), with: String(repeating: "c", count: 64))
        guard case .invalidOptions(let mismatch) = try drawError(request(changed)), mismatch.contains("exact identity") else {
            return XCTFail("identity mismatch")
        }
        let unmapped = source("typography.geometry.glyph-anatomy", data: #"{"font":\#(face),"glyph":"U+0042"}"#)
        guard case .invalidOptions = try drawError(request(unmapped)) else { return XCTFail("glyph without evidence") }
        let long = grid + String(repeating: " ", count: 65_536)
        XCTAssertEqual(try drawError(request(long)), .tooLong(limit: 65_536))
        let other = DiagramRequest(language: .mermaid, source: grid)
        XCTAssertEqual(try drawError(other), .unsupportedLanguage(.mermaid))
        let bad = TypographyDiagramOptions(provider: try options().provider, providerVersion: "Snapshot V1")
        guard case .invalidOptions = try drawError(request(grid), options: bad) else { return XCTFail("provider version") }
    }

    func testCancellationAndCaching() async throws {
        let registry = try DiagramRegistry([TypographyDiagramEngine.registration(options: try options())])
        let grid = request(source("typography.repertoire.glyph-grid", data: #"{"font":\#(face),"scalars":["U+0041"]}"#))
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await registry.render(grid)
        }
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch is CancellationError {}
        XCTAssertNil(registry.cached(grid))
        let rejected = request("{")
        do { _ = try await registry.render(rejected); XCTFail("expected a parse error") } catch let error as DiagramError {
            guard case .parse = error else { return XCTFail("\(error)") }
        }
        guard case .failure(.parse) = registry.cached(rejected) else { return XCTFail("rejected sources are cached") }
        #if canImport(CoreGraphics) && canImport(CoreText)
        let artwork = try await registry.render(grid)
        XCTAssertEqual(registry.cached(grid), .success(artwork))
        XCTAssertEqual(artwork.engineVersion, "typography-graphics-0.4.1+fixture-1")
        try Self.checkPDF(artwork)
        #else
        do { _ = try await registry.render(grid); XCTFail("expected no PDF") } catch let error as DiagramError {
            guard case .engine(let message) = error, message.contains("CoreGraphics") else { return XCTFail("\(error)") }
        }
        XCTAssertNil(registry.cached(grid))
        #endif
    }

    static func checkPDF(_ artwork: DiagramArtwork, file: StaticString = #filePath, line: UInt = #line) throws {
        #if canImport(CoreGraphics)
        XCTAssertEqual(artwork.pdf.prefix(5), Data("%PDF-".utf8), file: file, line: line)
        let document = try XCTUnwrap(CGDataProvider(data: artwork.pdf as CFData).flatMap { CGPDFDocument($0) }, file: file, line: line)
        XCTAssertEqual(document.numberOfPages, 1, file: file, line: line)
        let box = try XCTUnwrap(document.page(at: 1), file: file, line: line).getBoxRect(.mediaBox)
        XCTAssertEqual(Double(box.width), artwork.width, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(Double(box.height), artwork.height, accuracy: 0.001, file: file, line: line)
        XCTAssertNoThrow(try artwork.png(scale: 1), file: file, line: line)
        #endif
    }
}
