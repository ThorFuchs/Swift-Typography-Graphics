import DiagramKit
import Foundation
import TypographyDiagrams
import TypographyGraphics
import XCTest

/// `Examples/Catalog`: the manifest is complete and every request draws with the native provider.
///
/// `TYPOGRAPHY_CATALOG_REFERENCE` names the directory that `Tools/render_catalog_reference.py`
/// wrote: the same requests drawn from FontTools/HarfBuzz snapshots. Every native drawing must
/// then equal its reference byte for byte.
final class CatalogTests: XCTestCase {
    struct Manifest: Decodable {
        struct Example: Decodable {
            let file: String
            let tier: String?
            let title: String
            let summary: String
            let features: [String]
            let size: [Double]
        }
        struct Kind: Decodable {
            let id: String
            let title: String
            let symbol: String
            let summary: String
            let examples: [Example]
        }
        let types: [Kind]
    }

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Examples/Catalog")

    static func manifest() throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: folder.appendingPathComponent("catalog.json")))
    }

    func testManifestListsEveryFileAndStartsWithTheTiers() throws {
        let types = try Self.manifest().types
        for kind in types {
            let tiers = kind.examples.map(\.tier)
            XCTAssertEqual(Array(tiers.prefix(3)), ["simple", "advanced", "showcase"], kind.id)
            XCTAssertTrue(tiers.dropFirst(3).allSatisfy { $0 == nil }, "\(kind.id): variations have no tier")
            XCTAssertFalse(kind.title.isEmpty || kind.symbol.isEmpty || kind.summary.isEmpty, kind.id)
            for example in kind.examples {
                XCTAssertTrue(example.file.hasPrefix("\(kind.id)/\(example.tier ?? "variation")-"), example.file)
                XCTAssertFalse(example.title.isEmpty || example.summary.isEmpty, example.file)
                XCTAssertTrue((2...6).contains(example.features.count), example.file)
            }
        }
        let listed = types.flatMap(\.examples).map(\.file)
        XCTAssertEqual(Set(listed).count, listed.count)
        let onDisk = try types.flatMap { kind in
            try FileManager.default.contentsOfDirectory(atPath: Self.folder.appendingPathComponent(kind.id).path)
                .filter { $0.hasSuffix(".typography.json") }.map { "\(kind.id)/\($0)" }
        }
        XCTAssertEqual(listed.sorted(), onDisk.sorted())
    }

    func testEveryExampleDrawsWithTheNativeProvider() throws {
        let options = TypographyDiagramOptions(provider: try NativeFontProvider.bundled(), providerVersion: "native")
        let reference = ProcessInfo.processInfo.environment["TYPOGRAPHY_CATALOG_REFERENCE"].map { URL(fileURLWithPath: $0) }
        for example in try Self.manifest().types.flatMap(\.examples) {
            let source = try String(contentsOf: Self.folder.appendingPathComponent(example.file), encoding: .utf8)
            let drawing = try TypographyDiagramEngine.drawing(for: DiagramRequest(language: .typography, source: source), options: options)
            XCTAssertEqual(example.size.count, 2, example.file)
            XCTAssertEqual(drawing.scene.width, example.size[0], accuracy: 0.01, example.file)
            XCTAssertEqual(drawing.scene.height, example.size[1], accuracy: 0.01, example.file)
            if let reference {
                let svg = example.file.replacingOccurrences(of: ".typography.json", with: ".svg")
                let expected = try String(contentsOf: reference.appendingPathComponent(svg), encoding: .utf8)
                XCTAssertTrue(drawing.svg == expected, "\(example.file) differs from its FontTools/HarfBuzz reference")
            }
        }
    }
}
