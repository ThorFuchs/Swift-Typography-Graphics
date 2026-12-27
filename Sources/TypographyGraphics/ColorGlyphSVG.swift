import Foundation
import Typography

extension ColorGlyphRun {
    /// A `<g>` with the run at `size` user units per em, its baseline starting at (`x`, `y`).
    /// The IDs of its clips, masks and gradients begin with `idPrefix`, so every fragment of a
    /// document needs its own. Blend modes use `mix-blend-mode`, which a viewer must support.
    public func svgFragment(x: Double = 0, y: Double = 0, size: Double, idPrefix: String) -> String {
        var writer = ColorGlyphSVGWriter(prefix: idPrefix)
        let scale = size / Double(unitsPerEm)
        var body = ""
        for glyph in glyphs {
            let artwork = writer.draw(glyph.operation, in: glyph.bounds)
            body += writer.group(AffineMap(tx: glyph.x, ty: glyph.y), artwork)
        }
        let defs = writer.definitions.isEmpty ? "" : "<defs>\(writer.definitions.joined())</defs>"
        return "<g transform=\"\(writer.matrix(AffineMap(a: scale, d: -scale, tx: x, ty: y)))\">\(defs)\(body)</g>"
    }

    /// A document of its own, as large as the run's ink.
    public func svg(size: Double) -> String {
        let scale = size / Double(unitsPerEm), b = bounds ?? GlyphBounds(minX: 0, minY: 0, maxX: advance, maxY: Double(unitsPerEm))
        let box = [b.minX * scale, -b.maxY * scale, (b.maxX - b.minX) * scale, (b.maxY - b.minY) * scale].map { ColorGlyphSVGWriter.number($0) }
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(box[2])\" height=\"\(box[3])\" viewBox=\"\(box.joined(separator: " "))\">"
            + svgFragment(size: size, idPrefix: "glyph") + "</svg>"
    }
}

private struct ColorGlyphSVGWriter {
    let prefix: String
    var definitions: [String] = []
    private var ids: [String: String] = [:]
    /// Inside a mask every colour is white, so that luminance is opacity.
    private var masking = false

    init(prefix: String) { self.prefix = prefix }

    static func number(_ v: Double, _ scale: Double = 1000) -> String {
        let r = (v * scale).rounded() / scale
        return r == r.rounded() && abs(r) < 1e15 ? String(Int64(r)) : String(r)
    }
    func matrix(_ m: AffineMap) -> String {
        let linear = [m.a, m.b, m.c, m.d].map { Self.number($0, 1e8) }, move = [m.tx, m.ty].map { Self.number($0, 1e5) }
        return "matrix(\((linear + move).joined(separator: " ")))"
    }
    func group(_ m: AffineMap, _ body: String) -> String {
        body.isEmpty || m == AffineMap() ? body : "<g transform=\"\(matrix(m))\">\(body)</g>"
    }
    private func data(_ path: [GlyphPathElement]) -> String {
        func p(_ points: GlyphPoint...) -> String { points.map { "\(Self.number($0.x)) \(Self.number($0.y))" }.joined(separator: " ") }
        return path.map {
            switch $0 {
            case .move(let a): "M" + p(a)
            case .line(let a): "L" + p(a)
            case .quadratic(let c, let e): "Q" + p(c, e)
            case .cubic(let a, let b, let e): "C" + p(a, b, e)
            case .close: "Z"
            }
        }.joined()
    }
    private func rectangle(_ b: GlyphBounds) -> String {
        "x=\"\(Self.number(b.minX))\" y=\"\(Self.number(b.minY))\" width=\"\(Self.number(b.maxX - b.minX))\" height=\"\(Self.number(b.maxY - b.minY))\""
    }

    /// Equal definitions are written once. `body` gets the ID.
    private mutating func define(_ key: String, _ body: (String) -> String) -> String {
        if let id = ids[key] { return id }
        let id = "\(prefix)-\(ids.count)"
        ids[key] = id
        definitions.append(body(id))
        return id
    }

    private func color(_ c: PaintOperation.Ink, _ name: String, _ opacity: String) -> String {
        let hex = [c.red, c.green, c.blue].map { v in
            let digits = String(Int(v.rounded()), radix: 16)
            return digits.count < 2 ? "0" + digits : digits
        }.joined()
        return "\(name)=\"#\(masking ? "ffffff" : hex)\"" + (c.alpha < 1 ? " \(opacity)=\"\(Self.number(c.alpha, 1e5))\"" : "")
    }

    /// `fill="…"`. `map` is the brush's place in the coordinates of the filled shape.
    private mutating func fill(_ brush: PaintOperation.Brush, _ map: AffineMap = AffineMap()) -> String {
        switch brush {
        case .solid(let c): return color(c, "fill", "fill-opacity")
        case .linear(let a, let b, let all):
            return gradient("linearGradient", "x1=\"\(Self.number(a.x))\" y1=\"\(Self.number(a.y))\" x2=\"\(Self.number(b.x))\" y2=\"\(Self.number(b.y))\"", all, map)
        case .radial(let a, let r, let b, let s, let all):
            let focus = a == b ? "" : " fx=\"\(Self.number(a.x))\" fy=\"\(Self.number(a.y))\""
            return gradient("radialGradient", "cx=\"\(Self.number(b.x))\" cy=\"\(Self.number(b.y))\" r=\"\(Self.number(s))\"\(focus)"
                            + (r == 0 ? "" : " fr=\"\(Self.number(r))\""), all, map)
        }
    }
    private mutating func gradient(_ element: String, _ geometry: String, _ stops: [PaintOperation.Stop], _ map: AffineMap) -> String {
        let body = " gradientUnits=\"userSpaceOnUse\" \(geometry)" + (map == AffineMap() ? "" : " gradientTransform=\"\(matrix(map))\"") + ">"
            + stops.map { "<stop offset=\"\(Self.number($0.offset, 1e5))\" \(color($0.color, "stop-color", "stop-opacity"))/>" }.joined()
        return "fill=\"url(#\(define(element + body) { "<\(element) id=\"\($0)\"\(body)</\(element)>" }))\""
    }

    /// `area` is the part that may be painted, in the operation's own coordinates.
    mutating func draw(_ operation: PaintOperation, in area: GlyphBounds) -> String {
        switch operation {
        case .group(let children):
            var body = ""
            for child in children { body += draw(child, in: area) }
            return body
        case .fill(let brush):
            let paint = fill(brush)
            return "<rect \(rectangle(area)) \(paint)/>"
        case .clip(let path, _, .fill(let brush)):
            let paint = fill(brush)
            return "<path d=\"\(data(path))\" \(paint)/>"
        case .clip(let path, _, .transform(let map, .fill(let brush))):
            let paint = fill(brush, map)
            return "<path d=\"\(data(path))\" \(paint)/>"
        case .clip(let path, let bounds, let child):
            guard let inner = area.intersection(bounds) else { return "" }
            let body = draw(child, in: inner)
            if body.isEmpty { return "" }
            let shape = data(path)
            let id = define("clip" + shape) { "<clipPath id=\"\($0)\"><path d=\"\(shape)\"/></clipPath>" }
            return "<g clip-path=\"url(#\(id))\">\(body)</g>"
        case .transform(let map, let child):
            guard let inverse = map.inverse else { return "" }
            let body = draw(child, in: inverse.box(area))
            return group(map, body)
        case .masked(let child, let mask):
            let body = draw(child, in: area), outside = masking
            masking = true
            let shape = draw(mask, in: area)
            masking = outside
            if body.isEmpty || shape.isEmpty { return "" }
            let region = rectangle(area)
            let id = define("mask" + region + shape) { "<mask id=\"\($0)\" maskUnits=\"userSpaceOnUse\" \(region)>\(shape)</mask>" }
            return "<g mask=\"url(#\(id))\">\(body)</g>"
        case .blended(let source, let mode, let backdrop):
            // White over white has the same opacity in every blend mode.
            if masking { return draw(.group([backdrop, source]), in: area) }
            let name = switch mode {
            case .colorDodge: "color-dodge"
            case .colorBurn: "color-burn"
            case .hardLight: "hard-light"
            case .softLight: "soft-light"
            default: "\(mode)"
            }
            let below = draw(backdrop, in: area), above = draw(source, in: area)
            return "<g style=\"isolation:isolate\">\(below)<g style=\"mix-blend-mode:\(name)\">\(above)</g></g>"
        }
    }
}
