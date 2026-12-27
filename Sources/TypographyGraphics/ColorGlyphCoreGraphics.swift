#if canImport(CoreGraphics)
import CoreGraphics
import Typography

extension ColorGlyphRun {
    /// Draws the run at `size` points per em with its baseline starting at `origin`. The y axis
    /// of the context points up; pass `flipped` where it points down, as in UIKit and SwiftUI.
    /// Colours blend in the colour space of the context, which should be sRGB.
    public func draw(in context: CGContext, at origin: CGPoint = .zero, size: Double, flipped: Bool = false) {
        let scale = size / Double(unitsPerEm)
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: flipped ? -scale : scale)
        for glyph in glyphs {
            context.saveGState()
            context.translateBy(x: glyph.x, y: glyph.y)
            context.draw(glyph.operation, in: glyph.bounds)
            context.restoreGState()
        }
        context.restoreGState()
    }
}

extension CGContext {
    /// `area` is the part that may be painted, in the operation's own coordinates.
    func draw(_ operation: PaintOperation, in area: GlyphBounds) {
        switch operation {
        case .group(let children):
            for child in children { draw(child, in: area) }
        case .fill(let brush):
            fill(brush, in: area)
        case .clip(let path, _, .fill(.solid(let color))):
            addPath(.make(path))
            setFillColor(.make(color))
            fillPath(using: .winding)
        case .clip(let path, let bounds, let child):
            guard let inner = area.intersection(bounds) else { return }
            saveGState()
            addPath(.make(path))
            clip(using: .winding)
            draw(child, in: inner)
            restoreGState()
        case .transform(let map, let child):
            guard let inverse = map.inverse else { return }
            saveGState()
            concatenate(CGAffineTransform(a: map.a, b: map.b, c: map.c, d: map.d, tx: map.tx, ty: map.ty))
            draw(child, in: inverse.box(area))
            restoreGState()
        case .masked(let child, let mask):
            composite(child, .sourceIn, onto: mask, in: area)
        case .blended(let source, let mode, let backdrop):
            composite(source, mode.coreGraphics, onto: backdrop, in: area)
        }
    }

    private func composite(_ source: PaintOperation, _ mode: CGBlendMode, onto backdrop: PaintOperation, in area: GlyphBounds) {
        saveGState()
        clip(to: .make(area))
        beginTransparencyLayer(auxiliaryInfo: nil)
        draw(backdrop, in: area)
        saveGState()
        setBlendMode(mode)
        beginTransparencyLayer(auxiliaryInfo: nil)
        draw(source, in: area)
        endTransparencyLayer()
        restoreGState()
        endTransparencyLayer()
        restoreGState()
    }

    private func fill(_ brush: PaintOperation.Brush, in area: GlyphBounds) {
        let everywhere: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        switch brush {
        case .solid(let color):
            setFillColor(.make(color))
            fill(CGRect.make(area))
        case .linear(let a, let b, let stops):
            guard let gradient = CGGradient.make(stops) else { return }
            saveGState()
            clip(to: .make(area))
            drawLinearGradient(gradient, start: CGPoint(x: a.x, y: a.y), end: CGPoint(x: b.x, y: b.y), options: everywhere)
            restoreGState()
        case .radial(let a, let r, let b, let s, let stops):
            guard let gradient = CGGradient.make(stops) else { return }
            saveGState()
            clip(to: .make(area))
            drawRadialGradient(gradient, startCenter: CGPoint(x: a.x, y: a.y), startRadius: r,
                               endCenter: CGPoint(x: b.x, y: b.y), endRadius: s, options: everywhere)
            restoreGState()
        }
    }
}

private extension CGRect {
    static func make(_ b: GlyphBounds) -> CGRect { CGRect(x: b.minX, y: b.minY, width: b.maxX - b.minX, height: b.maxY - b.minY) }
}
private extension CGColor {
    static func make(_ c: PaintOperation.Ink) -> CGColor { CGColor(srgbRed: c.red / 255, green: c.green / 255, blue: c.blue / 255, alpha: c.alpha) }
}
private extension CGGradient {
    static func make(_ stops: [PaintOperation.Stop]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { CGColor.make($0.color) } as CFArray,
                   locations: stops.map { CGFloat($0.offset) })
    }
}
private extension CGPath {
    static func make(_ elements: [GlyphPathElement]) -> CGPath {
        let path = CGMutablePath()
        for element in elements {
            switch element {
            case .move(let a): path.move(to: CGPoint(x: a.x, y: a.y))
            case .line(let a): path.addLine(to: CGPoint(x: a.x, y: a.y))
            case .quadratic(let c, let e): path.addQuadCurve(to: CGPoint(x: e.x, y: e.y), control: CGPoint(x: c.x, y: c.y))
            case .cubic(let a, let b, let e):
                path.addCurve(to: CGPoint(x: e.x, y: e.y), control1: CGPoint(x: a.x, y: a.y), control2: CGPoint(x: b.x, y: b.y))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
private extension GlyphBlendMode {
    /// Only the modes that ``PaintOperation/blended(_:_:onto:)`` holds.
    var coreGraphics: CGBlendMode {
        switch self {
        case .screen: .screen
        case .overlay: .overlay
        case .darken: .darken
        case .lighten: .lighten
        case .colorDodge: .colorDodge
        case .colorBurn: .colorBurn
        case .hardLight: .hardLight
        case .softLight: .softLight
        case .difference: .difference
        case .exclusion: .exclusion
        case .multiply: .multiply
        case .hue: .hue
        case .saturation: .saturation
        case .color: .color
        case .luminosity: .luminosity
        default: .normal
        }
    }
}
#endif
