import Foundation
import Typography

/// Emoji and other colour glyphs, ready to draw as SVG or into a `CGContext`. Holds COLR
/// version 0 and 1 artwork of the exact face; pictures (sbix, CBDT) are refused by Swift-Typography.
public struct ColorGlyphRun: Sendable {
    struct Glyph: Sendable {
        /// Origin in font units, y up.
        var x, y: Double
        var bounds: GlyphBounds
        var operation: PaintOperation
    }
    let glyphs: [Glyph]
    /// Font units.
    public let advance: Double
    public let unitsPerEm: Int
    /// The box around all glyphs in font units, y up; nil for a run without ink.
    public let bounds: GlyphBounds?

    /// Shapes `text`, such as `"👩🏽‍🚀🇩🇪"`, and reads its artwork. `foreground` is for the parts
    /// that the font leaves in the text colour.
    public init(_ text: String, face: OutlineFace, foreground: GlyphColor = GlyphColor(red: 0, green: 0, blue: 0)) throws {
        let run = try face.shape(text, script: .emoji, language: nil)
        let paintings = try face.paintings(glyphs: run.glyphs.map(\.glyphID))
        var pen = 0.0, glyphs: [Glyph] = []
        for (glyph, painting) in zip(run.glyphs, paintings) {
            if let own = try Self.artwork(painting, foreground) {
                glyphs.append(Glyph(x: pen + glyph.xOffset, y: glyph.yOffset, bounds: own.0, operation: own.1))
            }
            pen += glyph.xAdvance
        }
        self.init(glyphs, advance: run.advance, unitsPerEm: face.metrics.unitsPerEm)
    }

    /// One glyph at the origin.
    public init(_ painting: GlyphPainting, unitsPerEm: Int, foreground: GlyphColor = GlyphColor(red: 0, green: 0, blue: 0)) throws(ColorGlyphDrawingError) {
        let own = try Self.artwork(painting, foreground)
        self.init(own.map { [Glyph(x: 0, y: 0, bounds: $0.0, operation: $0.1)] } ?? [], advance: painting.advance, unitsPerEm: unitsPerEm)
    }

    init(_ glyphs: [Glyph], advance: Double, unitsPerEm: Int) {
        self.glyphs = glyphs
        self.advance = advance
        self.unitsPerEm = unitsPerEm
        bounds = glyphs.map { AffineMap(tx: $0.x, ty: $0.y).box($0.bounds) }.reduce(nil) { all, b in all?.union(b) ?? b }
    }

    private static func artwork(_ painting: GlyphPainting, _ foreground: GlyphColor) throws(ColorGlyphDrawingError) -> (GlyphBounds, PaintOperation)? {
        guard let root = painting.root else { return nil }
        let operation = try PaintOperation(root, foreground: foreground)
        guard let box = painting.clipBox else { return try operation.extent().map { ($0, operation) } }
        return (box, .clip(box.rectangle, box, operation))
    }
}
