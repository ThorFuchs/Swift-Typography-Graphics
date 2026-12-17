import Foundation

/// A glyph instance from the provider, in font units. The UTF-8 cluster is not
/// a character or glyph index. Multiple glyphs may share the same cluster.
public struct PositionedGlyph: Codable, Sendable {
    public let glyphID: Int
    public let cluster: Int
    public let xAdvance: Double
    public let yAdvance: Double
    public let xOffset: Double
    public let yOffset: Double
    public let bounds: FontBounds?
    public let outline: [OutlineCommand]
    public init(glyphID: Int, cluster: Int, xAdvance: Double, yAdvance: Double = 0,
                xOffset: Double = 0, yOffset: Double = 0,
                bounds: FontBounds?, outline: [OutlineCommand]) {
        self.glyphID = glyphID; self.cluster = cluster
        self.xAdvance = xAdvance; self.yAdvance = yAdvance
        self.xOffset = xOffset; self.yOffset = yOffset; self.bounds = bounds; self.outline = outline
    }
}

public struct ShapedRun: Codable, Sendable {
    public let key: ShapingKey
    public let backend: String
    public let glyphs: [PositionedGlyph]
    public init(key: ShapingKey, backend: String, glyphs: [PositionedGlyph]) {
        self.key = key; self.backend = backend; self.glyphs = glyphs
    }

    func validate() throws {
        try key.validate()
        guard !backend.isEmpty, backend.utf8.count <= 100, (1...512).contains(glyphs.count) else {
            throw TypographyError.invalidSnapshot("Invalid shaped run metadata.")
        }
        var offsets = Set<Int>()
        var cursor = 0
        for scalar in key.text.unicodeScalars {
            offsets.insert(cursor)
            cursor += String(scalar).utf8.count
        }
        var lastCluster = 0
        var commandCount = 0
        for glyph in glyphs {
            guard (1...65535).contains(glyph.glyphID), offsets.contains(glyph.cluster),
                  glyph.cluster >= lastCluster,
                  FontPoint(glyph.xAdvance, glyph.yAdvance).valid,
                  glyph.yAdvance == 0,
                  FontPoint(glyph.xOffset, glyph.yOffset).valid,
                  glyph.outline.count <= 8192,
                  glyph.outline.allSatisfy(\.valid),
                  (glyph.bounds?.valid ?? true),
                  glyph.outline.isEmpty == (glyph.bounds == nil) else {
                throw TypographyError.invalidSnapshot("Invalid positioned glyph or horizontal run.")
            }
            lastCluster = glyph.cluster
            commandCount += glyph.outline.count
            guard commandCount <= 100_000 else { throw TypographyError.resourceLimit("Shaped run outlines") }
            var open = false
            for command in glyph.outline {
                switch command.kind {
                case .move:
                    guard !open else { throw TypographyError.invalidSnapshot("Unclosed contour") }
                    open = true
                case .close:
                    guard open else { throw TypographyError.invalidSnapshot("Close without contour") }
                    open = false
                default:
                    guard open else { throw TypographyError.invalidSnapshot("Segment without contour") }
                }
            }
            guard !open else { throw TypographyError.invalidSnapshot("Unclosed contour") }
        }
    }
}
