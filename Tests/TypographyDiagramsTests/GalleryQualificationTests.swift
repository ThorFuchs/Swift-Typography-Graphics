import DiagramKit
import Foundation
import TypographyDiagrams
import TypographyGraphics
import XCTest

/// The shared gallery cells (two faces × two profiles in `Examples/Galleries`) through the
/// DiagramKit adapter.
///
/// `TYPOGRAPHY_GALLERY_STUDY` names the directory that
/// `Tools/check_gallery_examples.py --render FONT_ROOT --out DIR` wrote: per cell the request,
/// the exact font snapshots and the SVG of the `typography-atlas` command. The test submits each
/// example file as a `DiagramRequest` and checks the decoded request, the face identity and the
/// output against that SVG. With `TYPOGRAPHY_GALLERY_OUT` it writes the SVG, the PDF where there
/// is one and `summary.json`, which `Tools/compare_gallery_hosts.py` compares across hosts.
/// With `TYPOGRAPHY_GALLERY_PROVIDER=native` the cells are drawn with ``NativeFontProvider``
/// instead of the snapshots, and must still give the study's SVG and the snapshots' geometry;
/// compare its output with a snapshot run using `compare_gallery_hosts.py --any-provider`.
@MainActor
final class GalleryQualificationTests: XCTestCase {
    /// The font evidence of the study: snapshots extracted with FontTools from Swift-Fonts d7ea8b1.
    static let providerVersion = "swift-fonts.d7ea8b1.snapshot-v1"
    /// The native evidence: Swift-Typography PR #21 (CT-T01I) over its pinned Swift-Fonts projection.
    static let nativeProviderVersion = "swift-typography.c124431.native"

    struct Glyph: Codable, Equatable {
        let scalar: String
        let glyphID: Int
        let advance: Double
        let bounds: FontBounds?
    }

    struct Cell: Codable, Equatable {
        let profile: String
        let faces: [FontReference]
        let providerVersion: String
        let width: Double
        let height: Double
        let svgBytes: Int
        let glyphs: [Glyph]
    }

    static var galleries: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/Galleries")
    }

    static func json(_ data: Data) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    func testSharedGalleryCellsThroughTheRegistry() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let study = environment["TYPOGRAPHY_GALLERY_STUDY"].map({ URL(fileURLWithPath: $0) }) else {
            throw XCTSkip("Set TYPOGRAPHY_GALLERY_STUDY to the output of Tools/check_gallery_examples.py --render")
        }
        let out = environment["TYPOGRAPHY_GALLERY_OUT"].map { URL(fileURLWithPath: $0) }
        if let out { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.galleries.path)
            .filter { $0.hasSuffix(".typography.json") }.sorted()
        XCTAssertEqual(files.count, 4)
        var summary: [String: Cell] = [:]
        var faces = Set<String>(), profiles = Set<String>()
        for file in files {
            let stem = String(file.dropLast(".json".count))
            let cell = study.appendingPathComponent(stem)
            let source = try String(contentsOf: Self.galleries.appendingPathComponent(file), encoding: .utf8)
            // The file the galleries submit is the request the study prepared.
            XCTAssertEqual(try Self.json(Data(source.utf8)), try Self.json(Data(contentsOf: cell.appendingPathComponent("request.json"))), file)
            let snapshots = try FileManager.default.contentsOfDirectory(atPath: cell.path).filter { $0.hasPrefix("font-") }.sorted()
                .map { try JSONDecoder().decode(FontSnapshot.self, from: Data(contentsOf: cell.appendingPathComponent($0))) }
            let native = environment["TYPOGRAPHY_GALLERY_PROVIDER"] == "native"
            let options = native
                ? TypographyDiagramOptions(provider: try NativeFontProvider.bundled(), providerVersion: Self.nativeProviderVersion)
                : try TypographyDiagramOptions(snapshots: snapshots, providerVersion: Self.providerVersion)
            let registry = try DiagramRegistry([TypographyDiagramEngine.registration(options: options)])
            let language = try XCTUnwrap(registry.language(forFileName: file))
            let request = DiagramRequest(language: language, source: source)

            let drawing = try TypographyDiagramEngine.drawing(for: request, options: options)
            let cli = try String(contentsOf: cell.appendingPathComponent("specimen.svg"), encoding: .utf8)
            XCTAssertEqual(drawing.svg, cli, "\(file): the adapter and typography-atlas differ")
            XCTAssertEqual(drawing.provenance.faces.count, 1)
            let face = try XCTUnwrap(drawing.provenance.faces.first)
            XCTAssertEqual(snapshots.map(\.identity), [face], file)
            faces.insert(face.sha256)
            profiles.insert(drawing.provenance.profile)

            let scalars = drawing.request.data.glyph.map { [$0] } ?? drawing.request.data.scalars ?? []
            let served = try options.provider.snapshot(for: face, scalars: scalars)
            if native {
                // Same geometry as the independent FontTools snapshot, glyph for glyph.
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                for scalar in scalars {
                    let a = snapshots[0].glyphs.first { $0.scalar == scalar }, b = served.glyphs.first { $0.scalar == scalar }
                    XCTAssertEqual(try a.map { try encoder.encode($0) }, try b.map { try encoder.encode($0) }, "\(file) \(scalar)")
                }
                XCTAssertEqual([served.family, served.style], [snapshots[0].family, snapshots[0].style], file)
                XCTAssertEqual([served.ascender, served.descender], [snapshots[0].ascender, snapshots[0].descender], file)
                XCTAssertEqual(served.xHeight, snapshots[0].xHeight, file)
                XCTAssertEqual(served.capHeight, snapshots[0].capHeight, file)
                XCTAssertEqual(served.unitsPerEm, snapshots[0].unitsPerEm, file)
            }
            let glyphs = try scalars.map { scalar in
                let glyph = try XCTUnwrap(served.glyphs.first { $0.scalar == scalar }, "\(file) maps \(scalar)")
                return Glyph(scalar: scalar, glyphID: glyph.glyphID, advance: glyph.advance, bounds: glyph.bounds)
            }
            summary[stem] = Cell(profile: drawing.provenance.profile, faces: drawing.provenance.faces,
                                 providerVersion: drawing.provenance.providerVersion, width: drawing.scene.width,
                                 height: drawing.scene.height, svgBytes: drawing.svg.utf8.count, glyphs: glyphs)
            try out.map { try Data(drawing.svg.utf8).write(to: $0.appendingPathComponent(stem + ".svg")) }

            #if canImport(CoreGraphics) && canImport(CoreText)
            let artwork = try await registry.render(request)
            XCTAssertEqual(artwork.svg, cli, file)
            XCTAssertEqual(artwork.width, drawing.scene.width)
            XCTAssertEqual(artwork.height, drawing.scene.height)
            try TypographyDiagramsTests.checkPDF(artwork)
            try out.map { try artwork.pdf.write(to: $0.appendingPathComponent(stem + ".pdf")) }
            try out.map { try artwork.png(scale: 2).write(to: $0.appendingPathComponent(stem + ".png")) }
            #endif
        }
        XCTAssertEqual(faces.count, 2)
        XCTAssertEqual(profiles, ["typography.geometry.glyph-anatomy", "typography.repertoire.glyph-grid"])
        if let out {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(summary).write(to: out.appendingPathComponent("summary.json"))
        }
    }
}
