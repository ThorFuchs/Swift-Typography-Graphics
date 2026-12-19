#if canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation

/// Draws a ``SpecimenScene`` as a one-page vector PDF with CoreGraphics.
///
/// Glyph outlines stay vector paths from the exact source face; nothing is re-shaped or
/// substituted. Labels, which the SVG leaves to the viewer's `sans-serif`, are set in
/// Helvetica with CoreText.
public struct SpecimenPDFWriter: Sendable {
    /// The PDF document's creator and keywords.
    public var creator: String
    public var keywords: [String]

    public init(creator: String = TypographyDiagramEngine.engineVersion, keywords: [String] = []) {
        self.creator = creator
        self.keywords = keywords
    }

    /// One page of `scene.width` × `scene.height` points.
    public func pdf(_ scene: SpecimenScene) throws(SpecimenSceneError) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: scene.width, height: scene.height)
        let info: [CFString: Any] = [
            kCGPDFContextTitle: scene.title,
            kCGPDFContextCreator: creator,
            kCGPDFContextKeywords: keywords.joined(separator: ", "),
        ]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else {
            throw SpecimenSceneError("unable to create a PDF context")
        }
        context.beginPDFPage(nil)
        // SVG coordinates: origin at the top left, y down.
        context.translateBy(x: 0, y: scene.height)
        context.scaleBy(x: 1, y: -1)
        context.setLineWidth(1)
        for element in scene.elements {
            draw(element, in: context)
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    private func color(_ color: SpecimenScene.Color, alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255,
                alpha: alpha)
    }

    private func paint(_ rect: CGRect, fill: SpecimenScene.Color?, stroke: SpecimenScene.Color?, ellipse: Bool,
                       in context: CGContext) {
        if let fill {
            context.setFillColor(color(fill))
            if ellipse { context.fillEllipse(in: rect) } else { context.fill(rect) }
        }
        if let stroke {
            context.setStrokeColor(color(stroke))
            if ellipse { context.strokeEllipse(in: rect) } else { context.stroke(rect) }
        }
    }

    private func draw(_ element: SpecimenScene.Element, in context: CGContext) {
        switch element {
        case let .rect(x, y, width, height, fill, stroke):
            paint(CGRect(x: x, y: y, width: width, height: height), fill: fill, stroke: stroke, ellipse: false, in: context)
        case let .circle(cx, cy, r, fill, stroke):
            paint(CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r), fill: fill, stroke: stroke, ellipse: true,
                  in: context)
        case let .line(x1, y1, x2, y2, stroke, dashed):
            context.saveGState()
            context.setStrokeColor(color(stroke))
            if dashed { context.setLineDash(phase: 0, lengths: [5, 4]) }
            context.move(to: CGPoint(x: x1, y: y1))
            context.addLine(to: CGPoint(x: x2, y: y2))
            context.strokePath()
            context.restoreGState()
        case let .path(segments, x, y, scaleX, scaleY, fill, opacity):
            let path = CGMutablePath()
            for segment in segments {
                switch segment {
                case let .move(x, y): path.move(to: CGPoint(x: x, y: y))
                case let .line(x, y): path.addLine(to: CGPoint(x: x, y: y))
                case let .quadratic(cx, cy, x, y):
                    path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
                case let .cubic(c1x, c1y, c2x, c2y, x, y):
                    path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: c1x, y: c1y),
                                  control2: CGPoint(x: c2x, y: c2y))
                case .close: path.closeSubpath()
                }
            }
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.scaleBy(x: scaleX, y: scaleY)
            context.addPath(path)
            context.setFillColor(color(fill, alpha: opacity))
            context.fillPath(using: .winding)
            context.restoreGState()
        case let .text(x, y, size, fill, value):
            let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attributes: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color(fill)]
            guard let string = CFAttributedStringCreate(nil, value as CFString, attributes as CFDictionary) else { return }
            let line = CTLineCreateWithAttributedString(string)
            context.saveGState()
            // Undo the page flip so the glyphs stand upright, with the baseline at y.
            context.translateBy(x: x, y: y)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}
#endif
