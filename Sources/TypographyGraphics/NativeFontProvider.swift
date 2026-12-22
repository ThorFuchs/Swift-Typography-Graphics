import Foundation
import Typography

/// Font snapshots computed on demand from Swift-Typography's public glyph geometry (CT-T01I)
/// over the Swift-Fonts runtime projection. The exact identity is honoured: a reference
/// resolves only to the face whose SHA-256 and face index it names, never to another cut.
///
/// Geometry is in font units, y up, exactly as `SnapshotFontProvider` serves FontTools
/// snapshots: nominal cmap glyphs, `hmtx` advances, ink bounds, `hhea` ascender/descender,
/// `OS/2` x-height and cap height, and family/style from the face's `name` table. Runs are
/// shaped with the face's default features by the platform backend (CoreText or HarfBuzz);
/// block inventories list the face's cmap. Explicit features, axes and colour stay on the
/// snapshot path.
public struct NativeFontProvider: FontOutlineProvider {
    /// How a ``FontReference/ref`` is read. Never guessed from its spelling.
    public enum ReferenceNamespace: Sendable { case selector, familyID }

    private let resolver: FaceResolver
    private let namespace: ReferenceNamespace

    public init(resolver: FaceResolver, namespace: ReferenceNamespace = .selector) {
        self.resolver = resolver
        self.namespace = namespace
    }

    /// Over the Swift-Fonts projection bundled with the pinned Swift-Typography revision.
    public static func bundled(namespace: ReferenceNamespace = .selector) throws -> NativeFontProvider {
        NativeFontProvider(resolver: try FaceResolver.bundled(), namespace: namespace)
    }

    /// Without a statement of what is needed there is nothing to compute; profiles that need
    /// explicit features, axes or colour stay on the snapshot path.
    public func snapshot(for reference: FontReference) throws -> FontSnapshot {
        throw TypographyError.invalidSnapshot("The native provider serves scalar outlines, default-feature runs and block inventories only.")
    }

    public func snapshot(for reference: FontReference, scalars: [String]) throws -> FontSnapshot {
        try snapshot(for: reference, evidence: FontEvidence(scalars: scalars))
    }

    public func snapshot(for reference: FontReference, evidence: FontEvidence) throws -> FontSnapshot {
        try reference.validate()
        let scalars = evidence.scalars
        guard scalars.count <= 512, Set(scalars).count == scalars.count, evidence.runs.count <= 32,
              evidence.blocks.count <= UnicodeRepertoire.blocks.count else {
            throw TypographyError.resourceLimit("Native snapshot evidence")
        }
        let face = try face(for: reference)
        let glyphs = try scalars.compactMap { try Self.glyph($0, in: face) }
        let runs = try evidence.runs.map { try Self.run($0, in: face, ref: reference.ref) }
        let coverage = try evidence.blocks.map { try Self.coverage($0, in: face) }
        let m = face.metrics
        let snapshot = FontSnapshot(version: coverage.isEmpty ? (runs.isEmpty ? 1 : 2) : 3,
                                    identity: reference, family: face.familyName ?? face.face.familyID,
                                    style: face.styleName ?? "", unitsPerEm: m.unitsPerEm,
                                    ascender: m.ascender, descender: m.descender,
                                    xHeight: m.xHeight, capHeight: m.capHeight,
                                    inspectedScalars: scalars, glyphs: glyphs,
                                    shapedRuns: runs.isEmpty ? nil : runs,
                                    unicodeVersion: coverage.isEmpty ? nil : UnicodeRepertoire.version,
                                    blockCoverage: coverage.isEmpty ? nil : coverage)
        try snapshot.validate()
        return snapshot
    }

    private func face(for reference: FontReference) throws -> OutlineFace {
        let query: FontQuery = namespace == .selector ? .selector(reference.ref) : .familyID(reference.ref)
        do {
            return try resolver.outlineFace(query, sha256: reference.sha256, faceIndex: UInt32(reference.faceIndex))
        } catch {
            switch error {
            case .identityNotInFamily, .invalidIdentity: throw TypographyError.fontIdentityMismatch(reference.ref)
            default: throw TypographyError.fontUnavailable("\(reference.ref): \(error)")
            }
        }
    }

    /// The nominal glyph, or nil where the face does not map the scalar.
    private static func glyph(_ code: String, in face: OutlineFace) throws -> SnapshotGlyph? {
        guard let scalar = Unicode.Scalar(try ScalarCode.parse(code)), face.glyphID(for: scalar) != nil else { return nil }
        let outline: GlyphOutline
        do { outline = try face.outline(for: scalar) } catch {
            throw TypographyError.glyphUnavailable("\(code): \(error)")
        }
        return SnapshotGlyph(scalar: code, glyphID: Int(outline.glyphID), advance: outline.advance,
                             bounds: outline.bounds.map(bounds), outline: outline.path.map(command))
    }

    /// Swift-Typography shapes Latin runs as English and Greek runs as Greek. Another language
    /// could select other glyphs (`locl`), so it is refused instead of being shaped as English.
    private static func run(_ key: ShapingKey, in face: OutlineFace, ref: String) throws -> ShapedRun {
        try key.validate()
        guard (key.features ?? []).isEmpty else {
            throw TypographyError.shapedRunUnavailable("\(ref): the native provider does not set explicit features.")
        }
        let script: TextScript
        switch (key.script, key.language) {
        case ("Latn", "en"): script = .latin
        case ("Grek", "el"): script = .greek
        default:
            throw TypographyError.shapedRunUnavailable("\(ref): the native provider shapes Latn in en and Grek in el, not \(key.script) in \(key.language).")
        }
        do {
            let run = try face.shape(key.text, script: script)
            let outlines = try face.outlines(glyphs: run.glyphs.map(\.glyphID))
            return ShapedRun(key: key, backend: "Swift-Typography " + run.backend.rawValue,
                             glyphs: zip(run.glyphs, outlines).map { glyph, outline in
                PositionedGlyph(glyphID: Int(glyph.glyphID), cluster: glyph.cluster,
                                xAdvance: glyph.xAdvance, yAdvance: glyph.yAdvance,
                                xOffset: glyph.xOffset, yOffset: glyph.yOffset,
                                bounds: outline.bounds.map(bounds), outline: outline.path.map(command))
            })
        } catch {
            throw TypographyError.shapedRunUnavailable("\(ref) / \(key.text): \(error)")
        }
    }

    private static func coverage(_ id: String, in face: OutlineFace) throws -> BlockCoverage {
        BlockCoverage(block: id, mapped: try UnicodeRepertoire.block(id).eligible.flatMap { range in
            range.filter { Unicode.Scalar($0).flatMap(face.glyphID(for:)) != nil }.map(ScalarCode.canonical)
        })
    }

    private static func bounds(_ b: GlyphBounds) -> FontBounds {
        FontBounds(minX: b.minX, minY: b.minY, maxX: b.maxX, maxY: b.maxY)
    }

    static func command(_ element: GlyphPathElement) -> OutlineCommand {
        func p(_ point: GlyphPoint) -> FontPoint { FontPoint(point.x, point.y) }
        switch element {
        case .move(let a): return OutlineCommand(.move, [p(a)])
        case .line(let a): return OutlineCommand(.line, [p(a)])
        case .quadratic(let c, let e): return OutlineCommand(.quadratic, [p(c), p(e)])
        case .cubic(let a, let b, let e): return OutlineCommand(.cubic, [p(a), p(b), p(e)])
        case .close: return OutlineCommand(.close)
        }
    }
}
