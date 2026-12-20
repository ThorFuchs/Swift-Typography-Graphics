import Foundation
import Typography

/// Font snapshots computed on demand from Swift-Typography's public glyph geometry (CT-T01I)
/// over the Swift-Fonts runtime projection. The exact identity is honoured: a reference
/// resolves only to the face whose SHA-256 and face index it names, never to another cut.
///
/// Geometry is in font units, y up, exactly as `SnapshotFontProvider` serves FontTools
/// snapshots: nominal cmap glyphs, `hmtx` advances, ink bounds, `hhea` ascender/descender,
/// `OS/2` x-height and cap height, and family/style from the face's `name` table. Shaped
/// runs, axes, features, block inventories and colour stay on the snapshot path.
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

    /// Without scalars there is nothing to inspect; profiles that need more than scalar
    /// outlines stay on the snapshot path.
    public func snapshot(for reference: FontReference) throws -> FontSnapshot {
        throw TypographyError.invalidSnapshot("The native provider serves scalar outline profiles only.")
    }

    public func snapshot(for reference: FontReference, scalars: [String]) throws -> FontSnapshot {
        try reference.validate()
        guard scalars.count <= 512, Set(scalars).count == scalars.count, (0...65535).contains(reference.faceIndex) else {
            throw TypographyError.resourceLimit("Native snapshot scalars")
        }
        let query: FontQuery = namespace == .selector ? .selector(reference.ref) : .familyID(reference.ref)
        let face: OutlineFace
        do {
            face = try resolver.outlineFace(query, sha256: reference.sha256, faceIndex: UInt32(reference.faceIndex))
        } catch {
            switch error {
            case .identityNotInFamily, .invalidIdentity: throw TypographyError.fontIdentityMismatch(reference.ref)
            default: throw TypographyError.fontUnavailable("\(reference.ref): \(error)")
            }
        }
        var glyphs: [SnapshotGlyph] = []
        for code in scalars {
            let value = try ScalarCode.parse(code)
            guard let scalar = Unicode.Scalar(value), face.glyphID(for: scalar) != nil else { continue }
            let outline: GlyphOutline
            do { outline = try face.outline(for: scalar) } catch {
                throw TypographyError.glyphUnavailable("\(code): \(error)")
            }
            glyphs.append(SnapshotGlyph(scalar: code, glyphID: Int(outline.glyphID), advance: outline.advance,
                                        bounds: outline.bounds.map { FontBounds(minX: $0.minX, minY: $0.minY,
                                                                                maxX: $0.maxX, maxY: $0.maxY) },
                                        outline: outline.path.map(Self.command)))
        }
        let m = face.metrics
        let snapshot = FontSnapshot(identity: reference, family: face.familyName ?? face.face.familyID,
                                    style: face.styleName ?? "", unitsPerEm: m.unitsPerEm,
                                    ascender: m.ascender, descender: m.descender,
                                    xHeight: m.xHeight, capHeight: m.capHeight,
                                    inspectedScalars: scalars, glyphs: glyphs)
        try snapshot.validate()
        return snapshot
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
