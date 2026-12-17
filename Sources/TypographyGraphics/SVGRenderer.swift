import Foundation

/// Static monochrome outline specimens. TY01 adds explicit provider-shaped runs;
/// the renderer itself never shapes text, synthesizes a face or substitutes fonts.
public struct TypographyRenderer: Sendable {
    private let provider: any FontOutlineProvider
    public init(provider: any FontOutlineProvider) { self.provider = provider }

    public func render(_ request: SpecimenRequest) throws -> String {
        guard request.profile.hasTY01Renderer else {
            throw TypographyError.profileNotImplemented(request.profile)
        }
        let p = request.properties
        if !request.profile.hasR0Renderer || request.data.sample != nil {
            return try shapedSpecimen(request)
        }
        guard request.data.sizes == nil, request.data.roles == nil, request.data.superfamily == nil else {
            throw TypographyError.invalidRequest("Unexpected R0 scalar profile data.")
        }
        let em = p.emSize ?? (request.profile == .glyphAnatomy ? 300 : 76)
        guard em.isFinite, (16...512).contains(em),
              (p.columns.map { (1...16).contains($0) } ?? true) else {
            throw TypographyError.invalidRequest("emSize 16...512 px; columns 1...16.")
        }
        if request.profile == .familyGrid {
            guard request.data.font == nil, request.data.glyph == nil, p.columns == nil,
                  let refs = request.data.fonts, (2...8).contains(refs.count),
                  let scalars = request.data.scalars, (1...16).contains(scalars.count) else {
                throw TypographyError.invalidRequest("family-grid requires 2...8 fonts and 1...16 scalars.")
            }
            try checkScalars(scalars)
            for (i, ref) in refs.enumerated() {
                guard !refs.prefix(i).contains(ref) else { throw TypographyError.invalidRequest("Duplicate comparison face.") }
            }
            let fonts = try refs.map { try resolve($0) }
            return try grid(fonts: fonts, scalars: scalars, columns: scalars.count,
                            em: em, showCodes: p.showCodepoints ?? true,
                            title: "Family comparison — equal em", separateRows: true)
        }
        guard request.data.fonts == nil, let ref = request.data.font else {
            throw TypographyError.invalidRequest("Expected one exact font reference.")
        }
        let font = try resolve(ref)
        if request.profile == .glyphAnatomy {
            guard request.data.scalars == nil, p.columns == nil, let scalar = request.data.glyph else {
                throw TypographyError.invalidRequest("glyph-anatomy requires one scalar.")
            }
            _ = try ScalarCode.parse(scalar)
            return try anatomy(font: font, scalar: scalar, em: em,
                               showCode: p.showCodepoints ?? true)
        }
        guard request.data.glyph == nil else {
            throw TypographyError.invalidRequest("Use scalars for the grid profiles.")
        }
        let defaults: [String]
        switch request.profile {
        case .fontCard: defaults = [65, 97, 71, 103].map(ScalarCode.canonical)
        case .alphabet:
            defaults = (65...90).map { ScalarCode.canonical(UInt32($0)) }
                + (97...122).map { ScalarCode.canonical(UInt32($0)) }
        case .numerals: defaults = (48...57).map { ScalarCode.canonical(UInt32($0)) }
        case .glyphGrid: defaults = []
        default: throw TypographyError.profileNotImplemented(request.profile)
        }
        let scalars = request.data.scalars ?? defaults
        try checkScalars(scalars)
        return try grid(fonts: [font], scalars: scalars,
                        columns: min(scalars.count, p.columns ?? (request.profile == .fontCard ? 4 : 8)),
                        em: em, showCodes: p.showCodepoints ?? true,
                        title: "\(font.family) — \(font.style)", separateRows: false)
    }

    private func resolve(_ ref: FontReference) throws -> FontSnapshot {
        try ref.validate()
        let snapshot = try provider.snapshot(for: ref)
        try snapshot.validate()
        guard snapshot.identity == ref else { throw TypographyError.fontIdentityMismatch(ref.ref) }
        return snapshot
    }

    private func checkScalars(_ values: [String]) throws {
        guard (1...128).contains(values.count), Set(values).count == values.count else {
            throw TypographyError.invalidRequest("Expected 1...128 distinct scalars.")
        }
        for scalar in values { _ = try ScalarCode.parse(scalar) }
    }

    private struct Cell {
        let font: FontSnapshot
        let scalar: String
        let glyph: SnapshotGlyph?
        var inspected: Bool { font.inspectedScalars.contains(scalar) }
    }

    private func grid(fonts: [FontSnapshot], scalars: [String], columns: Int,
                      em: Double, showCodes: Bool, title: String, separateRows: Bool) throws -> String {
        let cells = fonts.flatMap { font in
            scalars.map { scalar in
                Cell(font: font, scalar: scalar, glyph: font.glyphs.first { $0.scalar == scalar })
            }
        }
        guard cells.count <= 128,
              cells.reduce(0, { $0 + ($1.glyph?.outline.count ?? 0) }) <= 100_000 else {
            throw TypographyError.resourceLimit("Rendered cells or outline commands")
        }
        var left = 0.0, right = em, top = em, bottom = 0.0
        for cell in cells {
            let s = em / Double(cell.font.unitsPerEm)
            if let glyph = cell.glyph {
                right = max(right, glyph.advance * s)
                if let b = glyph.bounds {
                    left = min(left, b.minX * s); right = max(right, b.maxX * s)
                    top = max(top, b.maxY * s); bottom = min(bottom, b.minY * s)
                }
            }
        }
        let nameWidth: Double = separateRows ? 200 : 0
        let cw = max(100.0, right - left + 36)
        let ch = top - bottom + 56
        let rows = (cells.count + columns - 1) / columns
        let width = max(360, 48 + nameWidth + cw * Double(columns))
        let height = 100 + ch * Double(rows)
        try checkCanvas(width, height)
        var body = SVG.boundedLabel(24, 34, title, size: 20, maxWidth: width - 48)
        body += SVG.label(24, 56, "Independent scalar outlines • no shaping • em \(SVG.n(em)) px", size: 12, color: "#526473")
        for (i, cell) in cells.enumerated() {
            let row = i / columns, column = i % columns
            let x = 24 + nameWidth + Double(column) * cw
            let y = 72 + Double(row) * ch
            let origin = x + 18 - left
            let baseline = y + 12 + top
            if separateRows && column == 0 {
                body += SVG.boundedLabel(24, baseline, cell.font.family + " / " + cell.font.style, size: 12, maxWidth: nameWidth - 12)
            }
            body += SVG.rect(x + 2, y + 2, cw - 4, ch - 4, fill: "#f2f4f2", stroke: "#d8dfdf")
            body += SVG.line(x + 12, baseline, x + cw - 12, baseline, color: "#c5d2d1")
            if let glyph = cell.glyph {
                if glyph.outline.isEmpty {
                    body += SVG.label(x + 12, y + 26, "Empty glyph", size: 12, color: "#526473")
                } else {
                    body += SVG.path(glyph.outline, x: origin, y: baseline, scale: em / Double(cell.font.unitsPerEm))
                }
            } else {
                body += SVG.label(x + 12, y + 26, cell.inspected ? "Unmapped" : "Not inspected",
                                  size: 12, color: "#8e482d")
            }
            if showCodes {
                body += SVG.label(x + 12, y + ch - 12, cell.scalar, size: 11, color: "#526473")
            }
        }
        return SVG.document(width, height, title: title, body: body)
    }

    private func anatomy(font: FontSnapshot, scalar: String, em: Double, showCode: Bool) throws -> String {
        guard let glyph = font.glyphs.first(where: { $0.scalar == scalar }),
              let bounds = glyph.bounds, !glyph.outline.isEmpty else {
            throw TypographyError.glyphUnavailable(scalar)
        }
        let s = em / Double(font.unitsPerEm)
        let loX = min(0, bounds.minX)
        let hiX = max(glyph.advance, bounds.maxX)
        let hiY = max(bounds.maxY, max(font.ascender, max(font.xHeight ?? 0, font.capHeight ?? 0)))
        let loY = min(0, min(font.descender, bounds.minY))
        let width = max(560, (hiX - loX) * s + 300)
        let height = max(340, (hiY - loY) * s + 162)
        try checkCanvas(width, height)
        let ox = 56 - loX * s, baseline = 90 + hiY * s
        let right = width - 190
        let title = "Glyph anatomy / " + font.family
        var body = SVG.boundedLabel(24, 34, title, size: 20, maxWidth: width - 48)
        body += SVG.label(24, 56, "Font units • " + (showCode ? scalar + " • " : "") + "UPM \(font.unitsPerEm) • glyph ID \(glyph.glyphID)", size: 12, color: "#526473")
        var guides: [(String, Double)] = [("ascender", font.ascender), ("baseline", 0), ("descender", font.descender)]
        if let cap = font.capHeight { guides.append(("cap height", cap)) }
        if let x = font.xHeight { guides.append(("x-height", x)) }
        let ordered = guides.sorted { $0.1 > $1.1 }
        var nextLabelY = 76.0
        for (name, value) in ordered {
            let y = baseline - value * s
            let labelY = max(y + 4, nextLabelY)
            body += SVG.line(28, y, right, y, color: "#6c9e9a", dashed: true)
            body += SVG.line(right, y, right + 12, labelY - 4, color: "#6c9e9a")
            body += SVG.label(right + 17, labelY, "\(name) \(SVG.n(value))", size: 12, color: "#087b78")
            nextLabelY = labelY + 17
        }
        body += SVG.rect(ox + bounds.minX * s, baseline - bounds.maxY * s,
                         (bounds.maxX - bounds.minX) * s, (bounds.maxY - bounds.minY) * s,
                         fill: "none", stroke: "#c27c3e")
        body += SVG.path(glyph.outline, x: ox, y: baseline, scale: s)
        let measureY = baseline - loY * s + 26
        body += SVG.line(ox, 76, ox, measureY, color: "#a2b1b8", dashed: true)
        body += SVG.line(ox + glyph.advance * s, 76, ox + glyph.advance * s, measureY,
                         color: "#a2b1b8", dashed: true)
        body += SVG.line(ox, measureY, ox + glyph.advance * s, measureY, color: "#087b78")
        body += SVG.label(24, height - 23, "Advance \(SVG.n(glyph.advance)) • ink bounds [\(SVG.n(bounds.minX)), \(SVG.n(bounds.minY)) … \(SVG.n(bounds.maxX)), \(SVG.n(bounds.maxY))]", size: 12)
        return SVG.document(width, height, title: title, body: body)
    }

    private func checkCanvas(_ width: Double, _ height: Double) throws {
        guard width.isFinite, height.isFinite, width <= 12_000, height <= 12_000 else {
            throw TypographyError.resourceLimit("Canvas exceeds 12000 px; select fewer glyphs or a smaller em.")
        }
    }
}

private enum SVG {
    static func n(_ value: Double) -> String { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value) }
    static func escape(_ value: String) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 38: result += "&amp;"
            case 60: result += "&lt;"
            case 62: result += "&gt;"
            case 34: result += "&quot;"
            case 39: result += "&apos;"
            case 9, 10, 13, 32...0xd7ff, 0xe000...0xfffd, 0x10000...0x10ffff:
                result.unicodeScalars.append(scalar)
            default: result += "\u{fffd}"
            }
        }
        return result
    }
    static func document(_ width: Double, _ height: Double, title: String, body: String) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(n(width))\" height=\"\(n(height))\" viewBox=\"0 0 \(n(width)) \(n(height))\" role=\"img\"><title>\(escape(title))</title><rect width=\"100%\" height=\"100%\" fill=\"#fffcf6\"/>\(body)</svg>\n"
    }
    static func label(_ x: Double, _ y: Double, _ value: String, size: Int, color: String = "#192e3d") -> String {
        "<text x=\"\(n(x))\" y=\"\(n(y))\" font-family=\"sans-serif\" font-size=\"\(size)\" fill=\"\(color)\">\(escape(value))</text>"
    }
    static func boundedLabel(_ x: Double, _ y: Double, _ value: String, size: Int, maxWidth: Double, color: String = "#192e3d") -> String {
        let limit = max(1, Int(maxWidth / (Double(size) * 0.75)))
        let fitted = value.count > limit ? String(value.prefix(max(0, limit - 1))) + "…" : value
        return label(x, y, fitted, size: size, color: color)
    }
    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, fill: String, stroke: String) -> String {
        "<rect x=\"\(n(x))\" y=\"\(n(y))\" width=\"\(n(w))\" height=\"\(n(h))\" fill=\"\(fill)\" stroke=\"\(stroke)\"/>"
    }
    static func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, color: String, dashed: Bool = false) -> String {
        let dash = dashed ? " stroke-dasharray=\"5 4\"" : ""
        return "<line x1=\"\(n(x1))\" y1=\"\(n(y1))\" x2=\"\(n(x2))\" y2=\"\(n(y2))\" stroke=\"\(color)\"\(dash)/>"
    }
    static func path(_ commands: [OutlineCommand], x: Double, y: Double, scale: Double) -> String {
        let d = commands.map { command -> String in
            let prefix: String = switch command.kind {
            case .move: "M"
            case .line: "L"
            case .quadratic: "Q"
            case .cubic: "C"
            case .close: "Z"
            }
            return ([prefix] + command.points.flatMap { [n($0.x), n($0.y)] }).joined(separator: " ")
        }.joined(separator: " ")
        // Keep full scale precision; small per-em ratios must not be rounded to 3 digits.
        return "<path d=\"\(d)\" transform=\"translate(\(n(x)) \(n(y))) scale(\(scale) \(-scale))\" fill=\"#192e3d\" fill-rule=\"nonzero\"/>"
    }
}

extension TypographyRenderer {
    private struct ShapedRow {
        let font: FontSnapshot
        let run: ShapedRun
        let em: Double
        let label: String
        let lineHeight: Double?

        /// Bounds in output pixels, in a y-up coordinate system; include the
        /// complete pen advance, ink overhangs and declared vertical metrics.
        func extent() -> (left: Double, right: Double, top: Double, bottom: Double) {
            let scale = em / Double(font.unitsPerEm)
            var cursor = 0.0
            var left = 0.0, right = 0.0
            var top = max(0, font.ascender * scale)
            var bottom = min(0, font.descender * scale)
            for glyph in run.glyphs {
                if let b = glyph.bounds {
                    left = min(left, (cursor + glyph.xOffset + b.minX) * scale)
                    right = max(right, (cursor + glyph.xOffset + b.maxX) * scale)
                    top = max(top, (glyph.yOffset + b.maxY) * scale)
                    bottom = min(bottom, (glyph.yOffset + b.minY) * scale)
                }
                cursor += glyph.xAdvance
                left = min(left, cursor * scale)
                right = max(right, cursor * scale)
            }
            if let lineHeight, lineHeight > top - bottom {
                let extra = (lineHeight - (top - bottom)) / 2
                top += extra; bottom -= extra
            }
            return (left, right, top, bottom)
        }
    }

    private func shapedSpecimen(_ request: SpecimenRequest) throws -> String {
        let d = request.data, p = request.properties
        guard d.scalars == nil, d.glyph == nil, p.columns == nil, p.showCodepoints == nil else {
            throw TypographyError.invalidRequest("Shaped specimens do not take scalar-cell properties.")
        }
        let em = p.emSize ?? 68
        func validSize(_ n: Double) -> Bool { n.isFinite && (16...512).contains(n) }
        guard validSize(em) else { throw TypographyError.invalidRequest("emSize 16...512 px.") }
        func oneFont() throws -> FontSnapshot {
            guard d.fonts == nil, let ref = d.font, d.roles == nil, d.superfamily == nil else {
                throw TypographyError.invalidRequest("Expected one exact font.")
            }
            return try resolve(ref)
        }
        func sampleOr(_ preset: String) throws -> ShapingKey {
            try (d.sample ?? TextSample(kind: .preset, value: preset)).resolved()
        }
        func row(_ font: FontSnapshot, _ key: ShapingKey, _ size: Double,
                 _ name: String, _ lineHeight: Double? = nil) throws -> ShapedRow {
            guard validSize(size),
                  lineHeight.map({ $0.isFinite && $0 >= size && $0 <= 1024 }) ?? true else {
                throw TypographyError.invalidRequest("Invalid type size or line height.")
            }
            guard let run = font.shapedRuns?.first(where: { $0.key.matches(key) }),
                  run.glyphs.contains(where: { !$0.outline.isEmpty }) else {
                throw TypographyError.shapedRunUnavailable(font.identity.ref + " / " + key.text)
            }
            return ShapedRow(font: font, run: run, em: size, label: name, lineHeight: lineHeight)
        }
        let rows: [ShapedRow]
        let title: String
        switch request.profile {
        case .pangram, .fontCard:
            guard d.sizes == nil else { throw TypographyError.invalidRequest("Unexpected size series.") }
            let font = try oneFont()
            let key = try sampleOr(request.profile == .pangram ? "sample.pangram.en" : "sample.mixed-case")
            rows = [try row(font, key, em, font.family + " / " + font.style)]
            title = request.profile == .pangram ? "Pangram" : "Font card"
        case .familyGrid, .faceGrid, .superfamily:
            guard d.font == nil, d.roles == nil, d.sizes == nil,
                  let refs = d.fonts, (2...8).contains(refs.count),
                  d.sample != nil else {
                throw TypographyError.invalidRequest("Comparison requires 2...8 faces and one sample.")
            }
            for (i, ref) in refs.enumerated() {
                guard !refs.prefix(i).contains(ref) else {
                    throw TypographyError.invalidRequest("Duplicate comparison face.")
                }
            }
            let fonts = try refs.map { try resolve($0) }
            if request.profile == .faceGrid {
                guard fonts.allSatisfy({ $0.family == fonts[0].family }) else {
                    throw TypographyError.invalidRequest("face-grid requires a common font family.")
                }
            }
            if request.profile == .superfamily {
                guard let group = d.superfamily, !group.isEmpty, group.utf8.count <= 120 else {
                    throw TypographyError.invalidRequest("superfamily requires an explicit group label.")
                }
                title = "Superfamily / " + group
            } else {
                guard d.superfamily == nil else { throw TypographyError.invalidRequest("Unexpected group.") }
                title = request.profile == .faceGrid ? "Face comparison — equal em" : "Family comparison — equal em"
            }
            let key = try sampleOr("sample.mixed-case")
            rows = try fonts.map { try row($0, key, em, $0.family + " / " + $0.style) }
        case .waterfall:
            guard p.emSize == nil, let sizes = d.sizes, (2...12).contains(sizes.count),
                  sizes.allSatisfy(validSize),
                  zip(sizes, sizes.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
                throw TypographyError.invalidRequest("waterfall requires 2...12 strictly increasing px sizes.")
            }
            let font = try oneFont(), key = try sampleOr("sample.pangram.en")
            rows = try sizes.map { try row(font, key, $0, "") }
            title = "Waterfall / " + font.family
        case .typeScale:
            guard p.emSize == nil, d.font == nil, d.fonts == nil, d.sample == nil,
                  d.sizes == nil, d.superfamily == nil, let roles = d.roles,
                  (1...12).contains(roles.count), Set(roles.map(\.role)).count == roles.count,
                  roles.allSatisfy({ !$0.role.isEmpty && $0.role.utf8.count <= 60 }) else {
                throw TypographyError.invalidRequest("type-scale requires 1...12 distinct roles.")
            }
            rows = try roles.map { role in
                let font = try resolve(role.font)
                let key = try role.sample.resolved()
                return try row(font, key, role.size, role.role + " / " + font.family, role.lineHeight)
            }
            title = "Type scale"
        default:
            throw TypographyError.invalidRequest("Profile does not accept a shaped sample.")
        }
        return try renderRows(rows, title: title)
    }

    private func renderRows(_ rows: [ShapedRow], title: String) throws -> String {
        var segments = 0
        for row in rows {
            for glyph in row.run.glyphs {
                segments += glyph.outline.count
                guard segments <= 100_000 else { throw TypographyError.resourceLimit("Rendered run outlines") }
            }
        }
        let extents = rows.map { $0.extent() }
        let sampleWidth = extents.map { $0.right - $0.left }.max() ?? 0
        let width = max(520, sampleWidth + 64)
        let height = 88 + zip(rows, extents).reduce(0.0) { $0 + $1.1.top - $1.1.bottom + ($1.0.label.isEmpty ? 57 : 74) }
        try checkCanvas(width, height)
        var body = SVG.boundedLabel(24, 34, title, size: 22, maxWidth: width - 48)
        body += SVG.label(24, 56, "Positioned glyph outlines • exact source face • unscaled label text", size: 12, color: "#526473")
        var y = 74.0
        for (row, extent) in zip(rows, extents) {
            let compact = row.label.isEmpty
            let base = y + (compact ? 33 : 50) + extent.top
            let origin = 32 - extent.left
            let scale = row.em / Double(row.font.unitsPerEm)
            var cursor = 0.0
            let metrics = SVG.n(row.em) + " px"
                + (row.lineHeight.map { " / line " + SVG.n($0) + " px" } ?? "")
            // Never truncate evaluated numeric metrics when a long family name uses the label budget.
            if !compact {
                body += SVG.boundedLabel(24, y + 17, row.label, size: 13, maxWidth: width - 48, color: "#526473")
            }
            body += SVG.label(24, y + (compact ? 17 : 34), metrics, size: 12, color: "#526473")
            body += SVG.line(24, base, width - 24, base, color: "#c5d2d1")
            for glyph in row.run.glyphs {
                if !glyph.outline.isEmpty {
                    body += SVG.path(glyph.outline, x: origin + (cursor + glyph.xOffset) * scale,
                                     y: base - glyph.yOffset * scale, scale: scale)
                }
                cursor += glyph.xAdvance
            }
            y += extent.top - extent.bottom + (compact ? 57 : 74)
            body += SVG.line(24, y - 6, width - 24, y - 6, color: "#d8dfdf")
        }
        return SVG.document(width, height, title: title, body: body)
    }
}
