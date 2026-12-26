import Foundation
import TypographyGraphics

/// The drawing of one specimen SVG, read back element by element.
///
/// ``TypographyRenderer`` writes a small, fixed subset of SVG: rectangles, lines, circles,
/// glyph outlines with a translate-and-scale transform, and labels in `sans-serif` or, in the
/// refined finish, Inter, grouped by `<g>` elements that carry `data-*` evidence. ``SpecimenScene/init(svg:)`` reads exactly that
/// subset and rejects everything else, so the PDF never silently drops what the SVG shows.
public struct SpecimenScene: Sendable, Equatable {
    /// An sRGB colour from a `#rrggbb` paint.
    public struct Color: Sendable, Equatable {
        public let red: UInt8
        public let green: UInt8
        public let blue: UInt8
    }

    /// One segment of an outline, in the coordinates of the path's `d` attribute.
    public enum Segment: Sendable, Equatable {
        case move(Double, Double)
        case line(Double, Double)
        case quadratic(Double, Double, Double, Double)
        case cubic(Double, Double, Double, Double, Double, Double)
        case close
    }

    /// One drawn element, in document order.
    public enum Element: Sendable, Equatable {
        /// A rectangle; `nil` paint draws nothing. The stroke is one unit wide.
        case rect(x: Double, y: Double, width: Double, height: Double, fill: Color?, stroke: Color?)
        /// A one-unit line, dashed `5 4` when `dashed`.
        case line(x1: Double, y1: Double, x2: Double, y2: Double, stroke: Color, dashed: Bool)
        /// A circle with a one-unit stroke.
        case circle(cx: Double, cy: Double, r: Double, fill: Color?, stroke: Color?)
        /// A glyph outline: drawn at `translate(x y) scale(scaleX scaleY)` and filled with the
        /// non-zero rule.
        case path(segments: [Segment], x: Double, y: Double, scaleX: Double, scaleY: Double, fill: Color, opacity: Double)
        /// A rectangle with round corners and no stroke, from a refined specimen.
        case roundedRect(x: Double, y: Double, width: Double, height: Double, radius: Double, fill: Color)
        /// A label of a refined specimen in Inter, regular or semibold, that starts at, is centered on or ends at `x`.
        case label(x: Double, y: Double, size: Double, bold: Bool, anchor: Anchor, fill: Color, value: String)
        /// A `sans-serif` label whose baseline starts at (`x`, `y`).
        case text(x: Double, y: Double, size: Double, fill: Color, value: String)
    }

    /// Where a label stands relative to its `x`.
    public enum Anchor: String, Sendable, Equatable { case start, middle, end }

    /// The width of the page, in points.
    public let width: Double
    /// The height of the page, in points.
    public let height: Double
    /// The document title.
    public let title: String
    /// The drawn elements in painting order.
    public let elements: [Element]

    /// The most elements a scene may hold.
    public static let maximumElementCount = 250_000
    /// The longest SVG the reader accepts, in UTF-8 bytes.
    public static let maximumSVGLength = 32 * 1024 * 1024

    /// Reads `svg`, which must be in the subset that ``TypographyRenderer`` writes.
    public init(svg: String) throws(SpecimenSceneError) {
        guard svg.utf8.count <= Self.maximumSVGLength else { throw .resourceLimit("SVG length") }
        var reader = Reader(bytes: Array(svg.utf8))
        (width, height, title, elements) = try reader.document()
    }
}

/// Why an SVG is not one that ``SpecimenScene`` reads.
public struct SpecimenSceneError: Error, Sendable, Equatable, CustomStringConvertible {
    public let message: String
    init(_ message: String) { self.message = message }
    static func resourceLimit(_ what: String) -> Self { Self("resource limit: \(what)") }
    public var description: String { message }
}

private struct Reader {
    let bytes: [UInt8]
    var index = 0
    var elements: [SpecimenScene.Element] = []

    init(bytes: [UInt8]) { self.bytes = bytes }

    typealias E = SpecimenSceneError

    mutating func document() throws(E) -> (Double, Double, String, [SpecimenScene.Element]) {
        let root = try openTag()
        guard root.name == "svg", !root.selfClosing else { throw E("expected an <svg> root") }
        try root.allow(["xmlns", "width", "height", "viewBox", "role"])
        guard root.attributes["xmlns"] == "http://www.w3.org/2000/svg" else { throw E("unexpected SVG namespace") }
        let width = try root.number("width"), height = try root.number("height")
        guard width > 0, height > 0, width <= 100_000, height <= 100_000 else { throw E("invalid page size") }
        guard root.attributes["viewBox"] == "0 0 \(root.attributes["width"]!) \(root.attributes["height"]!)" else {
            throw E("the viewBox must match the page size")
        }
        let titleTag = try openTag()
        guard titleTag.name == "title", !titleTag.selfClosing, titleTag.attributes.isEmpty else {
            throw E("expected the document <title>")
        }
        let title = try content(until: "title")
        if peek("<desc>") {
            // The notes of a refined specimen: read aloud, not drawn.
            _ = try openTag()
            _ = try content(until: "desc")
        }
        try children(of: "svg", width: width, height: height)
        while index < bytes.count, [9, 10, 13, 32].contains(bytes[index]) { index += 1 }
        guard index == bytes.count else { throw E("content after </svg>") }
        return (width, height, title, elements)
    }

    mutating func children(of parent: String, width: Double, height: Double) throws(E) {
        while true {
            guard index < bytes.count else { throw E("unclosed <\(parent)>") }
            guard bytes[index] == UInt8(ascii: "<") else { throw E("unexpected text in <\(parent)>") }
            if peek("</") {
                index += 2
                let name = try name()
                guard name == parent, take(">") else { throw E("mismatched </\(name)>") }
                return
            }
            let tag = try openTag()
            guard elements.count < SpecimenScene.maximumElementCount else { throw .resourceLimit("elements") }
            switch tag.name {
            case "g":
                try tag.allow([])
                if !tag.selfClosing { try children(of: "g", width: width, height: height) }
            case "title":
                // Tooltips of a group: evidence for readers, not drawn.
                guard parent == "g", !tag.selfClosing, tag.attributes.isEmpty else { throw E("unexpected <title>") }
                _ = try content(until: "title")
            case "rect":
                guard tag.selfClosing else { throw E("<rect> must be empty") }
                try tag.allow(["x", "y", "width", "height", "rx", "fill", "stroke"])
                if tag.attributes["width"] == "100%" {
                    guard tag.attributes["height"] == "100%", tag.attributes["x"] == nil, tag.attributes["y"] == nil,
                          tag.attributes["stroke"] == nil, tag.attributes["rx"] == nil else { throw E("unexpected page background") }
                    elements.append(.rect(x: 0, y: 0, width: width, height: height, fill: try tag.paint("fill"), stroke: nil))
                } else {
                    let w = try tag.number("width"), h = try tag.number("height")
                    guard w >= 0, h >= 0 else { throw E("negative rectangle") }
                    if tag.attributes["rx"] != nil {
                        let radius = try tag.number("rx")
                        guard radius >= 0, 2 * radius <= min(w, h) + 0.01, let fill = try tag.paint("fill"), try tag.paint("stroke") == nil else {
                            throw E("unexpected round corners")
                        }
                        elements.append(.roundedRect(x: try tag.number("x"), y: try tag.number("y"), width: w, height: h, radius: radius, fill: fill))
                        continue
                    }
                    elements.append(.rect(x: try tag.number("x"), y: try tag.number("y"), width: w, height: h,
                                          fill: try tag.paint("fill"), stroke: try tag.paint("stroke")))
                }
            case "line":
                guard tag.selfClosing else { throw E("<line> must be empty") }
                try tag.allow(["x1", "y1", "x2", "y2", "stroke", "stroke-dasharray"])
                let dash = tag.attributes["stroke-dasharray"]
                guard dash == nil || dash == "5 4", let stroke = try tag.paint("stroke") else { throw E("unexpected line paint") }
                elements.append(.line(x1: try tag.number("x1"), y1: try tag.number("y1"), x2: try tag.number("x2"),
                                      y2: try tag.number("y2"), stroke: stroke, dashed: dash != nil))
            case "circle":
                guard tag.selfClosing else { throw E("<circle> must be empty") }
                try tag.allow(["cx", "cy", "r", "fill", "stroke"])
                let r = try tag.number("r")
                guard r >= 0 else { throw E("negative radius") }
                elements.append(.circle(cx: try tag.number("cx"), cy: try tag.number("cy"), r: r,
                                        fill: try tag.paint("fill"), stroke: try tag.paint("stroke")))
            case "path":
                guard tag.selfClosing else { throw E("<path> must be empty") }
                try tag.allow(["d", "transform", "fill", "fill-rule", "fill-opacity"])
                guard tag.attributes["fill-rule"] == "nonzero", let fill = try tag.paint("fill") else {
                    throw E("unexpected outline paint")
                }
                let opacity = tag.attributes["fill-opacity"] == nil ? 1 : try tag.number("fill-opacity")
                guard (0...1).contains(opacity) else { throw E("invalid fill-opacity") }
                let (x, y, sx, sy) = try transform(tag.attributes["transform"] ?? "")
                elements.append(.path(segments: try path(tag.attributes["d"] ?? ""), x: x, y: y, scaleX: sx, scaleY: sy,
                                      fill: fill, opacity: opacity))
            case "text":
                guard !tag.selfClosing else { throw E("<text> must have content") }
                let isInter = tag.attributes["font-family"] == InterMetrics.fontFamily
                try tag.allow(isInter ? ["x", "y", "font-family", "font-size", "font-weight", "text-anchor", "fill"] : ["x", "y", "font-family", "font-size", "fill"])
                guard isInter || tag.attributes["font-family"] == "sans-serif", let fill = try tag.paint("fill") else {
                    throw E("unexpected label font or paint")
                }
                let size = try tag.number("font-size")
                guard size > 0, size <= 1000 else { throw E("invalid font-size") }
                if isInter {
                    let weight = tag.attributes["font-weight"]
                    guard weight == nil || weight == "600", let anchor = SpecimenScene.Anchor(rawValue: tag.attributes["text-anchor"] ?? "start") else {
                        throw E("unexpected label weight or anchor")
                    }
                    elements.append(.label(x: try tag.number("x"), y: try tag.number("y"), size: size, bold: weight != nil, anchor: anchor, fill: fill,
                                           value: try content(until: "text")))
                    continue
                }
                elements.append(.text(x: try tag.number("x"), y: try tag.number("y"), size: size, fill: fill,
                                      value: try content(until: "text")))
            default:
                throw E("unsupported element <\(tag.name)>")
            }
        }
    }

    // MARK: Tags

    struct Tag {
        let name: String
        let attributes: [String: String]
        let selfClosing: Bool

        func allow(_ names: Set<String>) throws(E) {
            for key in attributes.keys where !names.contains(key) && !key.hasPrefix("data-") {
                throw E("unsupported attribute \(key) on <\(name)>")
            }
        }

        func number(_ key: String) throws(E) -> Double {
            guard let text = attributes[key], let value = Reader.number(text) else { throw E("invalid \(key) on <\(name)>") }
            return value
        }

        func paint(_ key: String) throws(E) -> SpecimenScene.Color? {
            guard let text = attributes[key] else { throw E("missing \(key) on <\(name)>") }
            if text == "none" { return nil }
            let digits = Array(text.utf8)
            guard digits.count == 7, digits[0] == UInt8(ascii: "#"),
                  let value = UInt32(String(decoding: digits[1...], as: UTF8.self), radix: 16) else {
                throw E("unsupported paint \(text)")
            }
            return .init(red: UInt8(value >> 16 & 0xff), green: UInt8(value >> 8 & 0xff), blue: UInt8(value & 0xff))
        }
    }

    mutating func openTag() throws(E) -> Tag {
        guard take("<") else { throw E("expected a tag") }
        let name = try name()
        var attributes: [String: String] = [:]
        while true {
            let spaced = skipSpace()
            if take("/>") { return Tag(name: name, attributes: attributes, selfClosing: true) }
            if take(">") { return Tag(name: name, attributes: attributes, selfClosing: false) }
            guard spaced else { throw E("malformed <\(name)>") }
            let key = try self.name()
            guard take("=\"") else { throw E("malformed attribute \(key)") }
            guard let end = bytes[index...].firstIndex(of: UInt8(ascii: "\"")) else { throw E("unterminated attribute") }
            let raw = String(decoding: bytes[index..<end], as: UTF8.self)
            index = end + 1
            guard attributes.updateValue(try Reader.decode(raw), forKey: key) == nil else { throw E("duplicate attribute \(key)") }
        }
    }

    mutating func name() throws(E) -> String {
        let start = index
        while index < bytes.count, Reader.isNameByte(bytes[index]) { index += 1 }
        guard index > start else { throw E("expected a name") }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    /// The text up to `</name>`, with entities decoded; no nested markup.
    mutating func content(until name: String) throws(E) -> String {
        guard let end = bytes[index...].firstIndex(of: UInt8(ascii: "<")) else { throw E("unclosed <\(name)>") }
        let raw = String(decoding: bytes[index..<end], as: UTF8.self)
        index = end
        guard take("</" + name + ">") else { throw E("unexpected markup in <\(name)>") }
        return try Reader.decode(raw)
    }

    mutating func skipSpace() -> Bool {
        let start = index
        while index < bytes.count, bytes[index] == UInt8(ascii: " ") { index += 1 }
        return index > start
    }

    func peek(_ text: String) -> Bool {
        let utf8 = Array(text.utf8)
        return index + utf8.count <= bytes.count && Array(bytes[index..<index + utf8.count]) == utf8
    }

    mutating func take(_ text: String) -> Bool {
        guard peek(text) else { return false }
        index += text.utf8.count
        return true
    }

    static func isNameByte(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: "-")
    }

    static func decode(_ raw: String) throws(E) -> String {
        guard raw.contains("&") else { return raw }
        var result = ""
        var rest = Substring(raw)
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            guard let semi = rest[amp...].firstIndex(of: ";") else { throw E("unterminated entity") }
            switch rest[rest.index(after: amp)..<semi] {
            case "amp": result += "&"
            case "lt": result += "<"
            case "gt": result += ">"
            case "quot": result += "\""
            case "apos": result += "'"
            case let other: throw E("unsupported entity &\(other);")
            }
            rest = rest[rest.index(after: semi)...]
        }
        return result + rest
    }

    static func number(_ text: some StringProtocol) -> Double? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) || [43, 45, 46, 101, 69].contains($0) }),
              let value = Double(text), value.isFinite else { return nil }
        return value
    }

    // MARK: Geometry

    /// `translate(x y) scale(sx sy)`, the only transform the renderer writes.
    func transform(_ text: String) throws(E) -> (Double, Double, Double, Double) {
        guard text.hasPrefix("translate("), text.hasSuffix(")") else { throw E("unsupported transform \(text)") }
        let parts = text.dropFirst("translate(".count).dropLast().components(separatedBy: ") scale(")
        guard parts.count == 2 else { throw E("unsupported transform \(text)") }
        let t = parts[0].split(separator: " "), s = parts[1].split(separator: " ")
        guard t.count == 2, s.count == 2, let x = Reader.number(t[0]), let y = Reader.number(t[1]),
              let sx = Reader.number(s[0]), let sy = Reader.number(s[1]), sx != 0, sy != 0 else {
            throw E("unsupported transform \(text)")
        }
        return (x, y, sx, sy)
    }

    /// Absolute `M`, `L`, `Q`, `C` and `Z` commands, separated by single spaces.
    func path(_ text: String) throws(E) -> [SpecimenScene.Segment] {
        var tokens = text.split(separator: " ")[...]
        var segments: [SpecimenScene.Segment] = []
        func numbers(_ count: Int) throws(E) -> [Double] {
            guard tokens.count >= count else { throw E("truncated path") }
            var values: [Double] = []
            for token in tokens.prefix(count) {
                guard let value = Reader.number(token) else { throw E("invalid path number \(token)") }
                values.append(value)
            }
            tokens = tokens.dropFirst(count)
            return values
        }
        while let command = tokens.popFirst() {
            switch command {
            case "M": let p = try numbers(2); segments.append(.move(p[0], p[1]))
            case "L": let p = try numbers(2); segments.append(.line(p[0], p[1]))
            case "Q": let p = try numbers(4); segments.append(.quadratic(p[0], p[1], p[2], p[3]))
            case "C": let p = try numbers(6); segments.append(.cubic(p[0], p[1], p[2], p[3], p[4], p[5]))
            case "Z": segments.append(.close)
            default: throw E("unsupported path command \(command)")
            }
        }
        return segments
    }
}
