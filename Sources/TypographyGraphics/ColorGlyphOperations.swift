import Foundation
import Typography

/// Why a colour glyph cannot be drawn. No packed colour font needs any of these operations.
public enum ColorGlyphDrawingError: Error, Equatable, Sendable {
    case unsupported(String)
}

/// The paint tree of Swift-Typography, reduced to what SVG and CoreGraphics both draw alike.
indirect enum PaintOperation: Equatable, Sendable {
    /// sRGB, 0...255, and straight opacity, 0...1.
    struct Ink: Equatable, Sendable {
        var red, green, blue: Double
        var alpha = 1.0
        static let white = Ink(red: 255, green: 255, blue: 255)
    }
    struct Stop: Equatable, Sendable {
        var offset: Double
        var color: Ink
    }
    enum Brush: Equatable, Sendable {
        case solid(Ink)
        case linear(GlyphPoint, GlyphPoint, [Stop])
        /// The start circle lies inside the end circle.
        case radial(GlyphPoint, Double, GlyphPoint, Double, [Stop])
    }

    case group([PaintOperation])
    /// Fills the current clip.
    case fill(Brush)
    case clip([GlyphPathElement], GlyphBounds, PaintOperation)
    case transform(AffineMap, PaintOperation)
    /// The first where the second is opaque.
    case masked(PaintOperation, by: PaintOperation)
    /// The first blended onto the second.
    case blended(PaintOperation, GlyphBlendMode, onto: PaintOperation)

    init(_ node: GlyphPaintNode, foreground: GlyphColor) throws(ColorGlyphDrawingError) {
        switch node {
        case .layers(let children):
            var all: [PaintOperation] = []
            for child in children { all.append(try PaintOperation(child, foreground: foreground)) }
            self = .group(all)
        case .fill(let fill):
            self = .fill(try Brush(fill, foreground: foreground))
        case .clip(let outline, let child):
            self = try outline.bounds.map { (b) throws(ColorGlyphDrawingError) in
                .clip(outline.path, b, try PaintOperation(child, foreground: foreground))
            } ?? .group([])
        case .clipBox(let b, let child):
            self = .clip(b.rectangle, b, try PaintOperation(child, foreground: foreground))
        case .transform(let m, let child):
            let map = AffineMap(a: m.xx, b: m.yx, c: m.xy, d: m.yy, tx: m.dx, ty: m.dy)
            self = map.inverse == nil ? .group([]) : .transform(map, try PaintOperation(child, foreground: foreground))
        case .composite(let source, let mode, let backdrop):
            let s = try PaintOperation(source, foreground: foreground), b = try PaintOperation(backdrop, foreground: foreground)
            switch mode {
            case .clear: self = .group([])
            case .source: self = s
            case .destination: self = b
            case .sourceOver: self = .group([b, s])
            case .destinationOver: self = .group([s, b])
            case .sourceIn: self = .masked(s, by: b)
            case .destinationIn: self = .masked(b, by: s)
            case .sourceOut, .destinationOut, .sourceAtop, .destinationAtop, .xor, .plus:
                throw .unsupported("composite mode \(mode)")
            default: self = .blended(s, mode, onto: b)
            }
        }
    }
}

extension PaintOperation {
    /// The box that holds all paint; nil for none. Throws where a fill has no clip around it.
    func extent() throws(ColorGlyphDrawingError) -> GlyphBounds? {
        switch self {
        case .group(let children):
            var all: GlyphBounds?
            for child in children {
                guard let b = try child.extent() else { continue }
                all = all?.union(b) ?? b
            }
            return all
        case .fill: throw .unsupported("fill without an outline")
        case .clip(_, let b, _): return b
        case .transform(let map, let child): return try child.extent().map(map.box)
        case .masked(let child, let mask):
            // One of the two may fill everything.
            if let b = try? child.extent() { return b }
            return try mask.extent()
        case .blended(let source, _, let backdrop):
            return try PaintOperation.group([backdrop, source]).extent()
        }
    }
}

extension PaintOperation.Brush {
    init(_ fill: GlyphFill, foreground: GlyphColor) throws(ColorGlyphDrawingError) {
        func stops(_ all: [GlyphGradientStop], _ extend: GlyphGradientExtend) throws(ColorGlyphDrawingError) -> [PaintOperation.Stop] {
            guard extend == .pad else { throw .unsupported("gradient extend \(extend)") }
            guard all.allSatisfy({ (0...1).contains($0.offset) }) else { throw .unsupported("gradient stop outside 0...1") }
            return PaintOperation.Stop.unpremultiplied(all.map { .init(offset: $0.offset, color: PaintOperation.Ink($0.color, foreground: foreground)) })
        }
        switch fill {
        case .solid(let color): self = .solid(PaintOperation.Ink(color, foreground: foreground))
        case .linear(let a, let b, let all, let extend): self = .linear(a, b, try stops(all, extend))
        case .radial(let a, let r, let b, let s, let all, let extend):
            let distance = hypot(b.x - a.x, b.y - a.y), line = try stops(all, extend)
            if distance + r <= s, r < s {
                self = .radial(a, r, b, s, line)
            } else if distance + s <= r, s < r {
                self = .radial(b, s, a, r, line.reversed().map { .init(offset: 1 - $0.offset, color: $0.color) })
            } else if a == b, r == s, let last = line.last {
                self = .solid(last.color)  // a gradient rounded down to a point, as in one flag of Noto; SVG draws it so
            } else { throw .unsupported("radial gradient between separate circles") }
        case .sweep: throw .unsupported("sweep gradient")
        }
    }
}

extension PaintOperation.Stop {
    /// COLR mixes premultiplied colours, SVG and CoreGraphics straight ones. Where colour and
    /// opacity both change, further stops bring the two together.
    static func unpremultiplied(_ stops: [Self]) -> [Self] {
        var result = Array(stops.prefix(1))
        for (from, to) in zip(stops, stops.dropFirst()) {
            let a = from.color, b = to.color
            if a.alpha != b.alpha, (a.red, a.green, a.blue) != (b.red, b.green, b.blue), from.offset < to.offset {
                for step in 1..<8 {
                    let t = Double(step) / 8, alpha = a.alpha + (b.alpha - a.alpha) * t
                    func mix(_ x: Double, _ y: Double) -> Double { (x * a.alpha * (1 - t) + y * b.alpha * t) / alpha }
                    result.append(.init(offset: from.offset + (to.offset - from.offset) * t,
                                        color: .init(red: mix(a.red, b.red), green: mix(a.green, b.green), blue: mix(a.blue, b.blue), alpha: alpha)))
                }
            }
            result.append(to)
        }
        return result
    }
}

extension PaintOperation.Ink {
    init(_ color: GlyphPaintColor, foreground: GlyphColor) {
        let c = if case .color(let own) = color.paint { own } else { foreground }
        self.init(red: Double(c.red), green: Double(c.green), blue: Double(c.blue), alpha: color.alpha * Double(c.alpha) / 255)
    }
}

/// `x' = a·x + c·y + tx`, `y' = b·x + d·y + ty`.
struct AffineMap: Equatable, Sendable {
    var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0

    var inverse: AffineMap? {
        let det = a * d - b * c
        guard det != 0, (1 / det).isFinite else { return nil }
        return AffineMap(a: d / det, b: -b / det, c: -c / det, d: a / det, tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
    }
    /// The box around the mapped box.
    func box(_ r: GlyphBounds) -> GlyphBounds {
        let x = [r.minX, r.maxX, r.minX, r.maxX], y = [r.minY, r.minY, r.maxY, r.maxY]
        let u = zip(x, y).map { a * $0 + c * $1 + tx }, v = zip(x, y).map { b * $0 + d * $1 + ty }
        return GlyphBounds(minX: u.min()!, minY: v.min()!, maxX: u.max()!, maxY: v.max()!)
    }
}

extension GlyphBounds {
    var rectangle: [GlyphPathElement] {
        [.move(GlyphPoint(x: minX, y: minY)), .line(GlyphPoint(x: maxX, y: minY)), .line(GlyphPoint(x: maxX, y: maxY)),
         .line(GlyphPoint(x: minX, y: maxY)), .close]
    }
    func intersection(_ o: GlyphBounds) -> GlyphBounds? {
        let r = (max(minX, o.minX), max(minY, o.minY), min(maxX, o.maxX), min(maxY, o.maxY))
        return r.0 < r.2 && r.1 < r.3 ? GlyphBounds(minX: r.0, minY: r.1, maxX: r.2, maxY: r.3) : nil
    }
    func union(_ o: GlyphBounds) -> GlyphBounds {
        GlyphBounds(minX: min(minX, o.minX), minY: min(minY, o.minY), maxX: max(maxX, o.maxX), maxY: max(maxY, o.maxY))
    }
}
