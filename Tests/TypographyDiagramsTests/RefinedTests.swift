import Foundation
import TypographyDiagrams
import TypographyGraphics
import XCTest

/// The refined finish over every catalogue example.
///
/// `TYPOGRAPHY_REFINED_SVGS` names a folder of refined SVGs of the profiles that need prepared snapshots; they are
/// checked in the same way.
final class RefinedTests: XCTestCase {
    private func requests() throws -> [(name: String, request: SpecimenRequest)] {
        try CatalogTests.manifest().types.flatMap(\.examples).map {
            ($0.file, try SpecimenRequest.decodeJSON(Data(contentsOf: CatalogTests.folder.appendingPathComponent($0.file))))
        }
    }

    private struct Box { let left, right, top, bottom: Double; let value: String }

    private func labels(_ scene: SpecimenScene) -> [Box] {
        scene.elements.compactMap { element in
            guard case let .label(x, y, size, bold, anchor, _, value) = element else { return nil }
            let w = InterMetrics.width(of: value, size: size, bold: bold), left = anchor == .start ? x : anchor == .middle ? x - w / 2 : x - w
            return Box(left: left, right: left + w, top: y - size * 0.7, bottom: y, value: value)
        }
    }

    private func check(_ svg: String, _ name: String) throws {
        let scene = try SpecimenScene(svg: svg), boxes = labels(scene)
        for (i, a) in boxes.enumerated() {
            XCTAssertTrue(a.left >= 0 && a.right <= scene.width && a.top >= 0 && a.bottom <= scene.height, "\(name): \(a.value) leaves the page")
            XCTAssertFalse(a.value.contains("…"), "\(name): \(a.value)")
            for b in boxes[(i + 1)...] where a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom {
                XCTFail("\(name): \(a.value) and \(b.value) overlap")
            }
        }
        for element in scene.elements {
            if case .text = element { XCTFail("\(name): a label of the plain finish") }
        }
    }

    func testLabelsStayOnThePageAndApart() throws {
        let provider = try NativeFontProvider.bundled()
        for (name, request) in try requests() {
            let light = try TypographyRenderer(provider: provider, finish: .refined).render(request)
            try check(light, name)
            let dark = try TypographyRenderer(provider: provider, colors: .refinedDark, finish: .refined, showsNotes: true).render(request)
            try check(dark, name + " dark")
            XCTAssertTrue(light.contains("height=\"100%\" fill=\"#ffffff\"") && dark.contains("height=\"100%\" fill=\"#1c1c1e\""), name)
        }
        guard let folder = ProcessInfo.processInfo.environment["TYPOGRAPHY_REFINED_SVGS"].map({ URL(fileURLWithPath: $0) }) else { return }
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "svg" {
            try check(String(contentsOf: file, encoding: .utf8), file.lastPathComponent)
        }
    }

    /// The letters are the subject: both finishes draw the same outlines at the same scale.
    func testOutlinesAreTheSameInBothFinishes() throws {
        let provider = try NativeFontProvider.bundled()
        func outlines(_ svg: String) throws -> [String] {
            try SpecimenScene(svg: svg).elements.compactMap { element in
                guard case let .path(segments, _, _, sx, sy, _, _) = element else { return nil }
                return "\(segments) \(sx) \(sy)"
            }.sorted()
        }
        for (name, request) in try requests() {
            XCTAssertEqual(try outlines(TypographyRenderer(provider: provider, finish: .plain).render(request)),
                           try outlines(TypographyRenderer(provider: provider, finish: .refined).render(request)), name)
        }
    }

    func testTitleAndNotesCanBeLeftToTheDocument() throws {
        let provider = try NativeFontProvider.bundled()
        for (name, request) in try requests() {
            let quiet = try TypographyRenderer(provider: provider, finish: .refined, showsTitle: false).render(request)
            let full = try TypographyRenderer(provider: provider, finish: .refined, showsNotes: true).render(request)
            let short = try SpecimenScene(svg: quiet), long = try SpecimenScene(svg: full)
            XCTAssertTrue(quiet.contains("<title>\(short.title)</title><desc>"), name)
            XCTAssertLessThan(short.height, long.height, name)
            XCTAssertFalse(labels(short).contains { $0.value == short.title }, name)
        }
    }
}
