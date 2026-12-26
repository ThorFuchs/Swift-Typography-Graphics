import Foundation

/// Static monochrome outline specimens. TY01 adds explicit provider-shaped runs;
/// the renderer itself never shapes text, synthesizes a face or substitutes fonts.
public struct TypographyRenderer: Sendable {
    private let provider: any FontOutlineProvider
    /// The colors of the page, the letters and everything around them.
    public var colors: SpecimenColors
    /// How the specimen is finished. A refined one on the light sheet uses ``SpecimenColors/refined``.
    public var finish: SpecimenFinish
    /// Whether the drawing of a refined specimen has its heading. Without it, the document names the specimen.
    public var showsTitle: Bool
    /// Whether methods and technical data are in the drawing of a refined specimen. Its description always has them.
    public var showsNotes: Bool

    public init(provider: any FontOutlineProvider, colors: SpecimenColors = .light, finish: SpecimenFinish = .refined,
                showsTitle: Bool = true, showsNotes: Bool = false) {
        self.provider = provider
        self.colors = colors
        self.finish = finish
        self.showsTitle = showsTitle
        self.showsNotes = showsNotes
    }

    public func render(_ request: SpecimenRequest) throws -> String {
        let sheet = finish == .refined && colors == .light ? SpecimenColors.refined : colors
        return try SheetFinish.$current.withValue(SheetFinish(finish: finish, showsTitle: showsTitle, showsNotes: showsNotes)) {
            try SpecimenColors.$current.withValue(sheet) { try draw(request) }
        }
    }

    private func draw(_ request: SpecimenRequest) throws -> String {
        guard request.profile.hasTY05Renderer else {
            throw TypographyError.profileNotImplemented(request.profile)
        }
        let p = request.properties, d = request.data
        if !request.profile.hasTY03Renderer { return try advancedStudy(request) }
        guard d.x == nil, d.y == nil, d.fixed == nil, d.instances == nil, d.emojiGroup == nil,
              d.emojiVersion == nil, p.pageSize == nil else { throw TypographyError.invalidRequest("Unexpected TY04/TY05 fields.") }
        if !request.profile.hasTY02Renderer { return try analyticalStudy(request) }
        guard d.samples == nil, d.trials == nil else { throw TypographyError.invalidRequest("Unexpected TY03 fields.") }
        if !request.profile.hasTY01Renderer { return try atlasOrGeometry(request) }
        guard d.block == nil, d.blocks == nil, d.unicodeVersion == nil,
              p.page == nil, p.rowsPerPage == nil, p.normalization == nil, p.showHandles == nil,
              d.probe == nil || request.profile == .glyphGrid else {
            throw TypographyError.invalidRequest("Unexpected TY02 fields.")
        }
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
            let fonts = try refs.map { try resolve($0, scalars: scalars) }
            return try grid(fonts: fonts, scalars: scalars, columns: scalars.count,
                            em: em, showCodes: p.showCodepoints ?? !SheetFinish.isRefined,
                            title: "Family comparison — equal em", separateRows: true)
        }
        guard request.data.fonts == nil, let ref = request.data.font else {
            throw TypographyError.invalidRequest("Expected one exact font reference.")
        }
        // Scalars this specimen inspects, so that on-demand providers know what to compute.
        let wanted: [String]
        if request.profile == .glyphAnatomy { wanted = request.data.glyph.map { [$0] } ?? [] }
        else if let probe = request.data.probe { wanted = UnicodeRepertoire.probes[probe] ?? [] }
        else { wanted = request.data.scalars ?? Self.defaultScalars(request.profile) }
        let font = try resolve(ref, scalars: wanted)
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
        guard [.fontCard, .alphabet, .numerals, .glyphGrid].contains(request.profile) else {
            throw TypographyError.profileNotImplemented(request.profile)
        }
        let defaults = Self.defaultScalars(request.profile)
        let scalars: [String]
        if let probe = request.data.probe {
            guard request.data.scalars == nil, let selection = UnicodeRepertoire.probes[probe] else {
                throw TypographyError.invalidRequest("Expected one known probe or explicit scalars.")
            }
            scalars = selection
            guard Set(scalars).isSubset(of: Set(font.inspectedScalars)) else {
                throw TypographyError.invalidSnapshot("Incomplete named probe.")
            }
        } else { scalars = request.data.scalars ?? defaults }
        try checkScalars(scalars)
        if SheetFinish.isRefined {
            let cells = scalars.map { scalar in Cell(font: font, scalar: scalar, glyph: font.glyphs.first { $0.scalar == scalar }) }
            guard cells.reduce(0, { $0 + ($1.glyph?.outline.count ?? 0) }) <= 100_000 else { throw TypographyError.resourceLimit("Rendered cells or outline commands") }
            return try refinedGrid(cells, columns: min(scalars.count, p.columns ?? (request.profile == .fontCard ? 4 : request.profile == .numerals ? 10 : 8)), em: em,
                                   showCodes: p.showCodepoints ?? (request.profile == .glyphGrid), probe: request.data.probe, isCard: request.profile == .fontCard)
        }
        return try grid(fonts: [font], scalars: scalars,
                        columns: min(scalars.count, p.columns ?? (request.profile == .fontCard ? 4 : 8)),
                        em: em, showCodes: p.showCodepoints ?? true,
                        title: "\(font.family) — \(font.style)" + (request.data.probe.map { " / " + $0 } ?? ""), separateRows: false)
    }

    private static func defaultScalars(_ profile: SpecimenProfile) -> [String] {
        switch profile {
        case .fontCard: [65, 97, 71, 103].map(ScalarCode.canonical)
        case .alphabet: (65...90).map { ScalarCode.canonical(UInt32($0)) } + (97...122).map { ScalarCode.canonical(UInt32($0)) }
        case .numerals: (48...57).map { ScalarCode.canonical(UInt32($0)) }
        default: []
        }
    }

    private func resolve(_ ref: FontReference, scalars: [String]) throws -> FontSnapshot {
        try resolve(ref, FontEvidence(scalars: scalars))
    }

    /// Without `evidence` the provider must hold a complete prepared snapshot.
    private func resolve(_ ref: FontReference, _ evidence: FontEvidence? = nil) throws -> FontSnapshot {
        try ref.validate()
        let snapshot = try evidence.map { try provider.snapshot(for: ref, evidence: $0) } ?? provider.snapshot(for: ref)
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

    struct Cell {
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
        if SheetFinish.isRefined { return try refinedFamilies(fonts, cells: cells, columns: columns, em: em, showCodes: showCodes) }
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
        if SheetFinish.isRefined { return try refinedAnatomy(font: font, glyph: glyph, bounds: bounds, em: em, showCode: showCode) }
        let s = em / Double(font.unitsPerEm)
        let loX = min(0, bounds.minX)
        let hiX = max(glyph.advance, bounds.maxX)
        let hiY = max(bounds.maxY, max(font.ascender, max(font.xHeight ?? 0, font.capHeight ?? 0)))
        let loY = min(0, min(font.descender, bounds.minY))
        let width = max(560, (hiX - loX) * s + 300)
        let height = max(340, (hiY - loY) * s + 183)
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
        body += SVG.label(24, height - 43, "Advance \(SVG.n(glyph.advance)) • ink bounds [\(SVG.n(bounds.minX)), \(SVG.n(bounds.minY)) … \(SVG.n(bounds.maxX)), \(SVG.n(bounds.maxY))]", size: 12)
        body += SVG.label(24, height - 23, "Ink width \(SVG.n(bounds.maxX - bounds.minX)) • left bearing \(SVG.n(bounds.minX)) • right bearing \(SVG.n(glyph.advance - bounds.maxX))", size: 12, color: "#526473")
        return SVG.document(width, height, title: title, body: body)
    }

    private func checkCanvas(_ width: Double, _ height: Double) throws {
        guard width.isFinite, height.isFinite, width <= 12_000, height <= 12_000 else {
            throw TypographyError.resourceLimit("Canvas exceeds 12000 px; select fewer glyphs or a smaller em.")
        }
    }
}

enum SVG {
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
    /// A color of the light sheet in the colors of the specimen that is drawn. Colors of a font do not come here.
    static func paint(_ color: String) -> String { SpecimenColors.current.paint(color) }
    static func document(_ width: Double, _ height: Double, title: String, body: String) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(n(width))\" height=\"\(n(height))\" viewBox=\"0 0 \(n(width)) \(n(height))\" role=\"img\"><title>\(escape(title))</title><rect width=\"100%\" height=\"100%\" fill=\"\(paint("#fffcf6"))\"/>\(body)</svg>\n"
    }
    static func label(_ x: Double, _ y: Double, _ value: String, size: Int, color: String = "#192e3d") -> String {
        "<text x=\"\(n(x))\" y=\"\(n(y))\" font-family=\"sans-serif\" font-size=\"\(size)\" fill=\"\(paint(color))\">\(escape(value))</text>"
    }
    static func boundedLabel(_ x: Double, _ y: Double, _ value: String, size: Int, maxWidth: Double, color: String = "#192e3d") -> String {
        let limit = max(1, Int(maxWidth / (Double(size) * 0.75)))
        let fitted = value.count > limit ? String(value.prefix(max(0, limit - 1))) + "…" : value
        return label(x, y, fitted, size: size, color: color)
    }
    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, fill: String, stroke: String) -> String {
        "<rect x=\"\(n(x))\" y=\"\(n(y))\" width=\"\(n(w))\" height=\"\(n(h))\" fill=\"\(paint(fill))\" stroke=\"\(paint(stroke))\"/>"
    }
    /// A light ground that stays light on a dark page.
    static func plate(_ x: Double, _ y: Double, _ w: Double, _ h: Double, radius: Double = 0) -> String {
        "<rect x=\"\(n(x))\" y=\"\(n(y))\" width=\"\(n(w))\" height=\"\(n(h))\"\(radius > 0 ? " rx=\"\(n(radius))\"" : "") fill=\"#f5f5f5\" stroke=\"none\"/>"
    }
    static func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, color: String, dashed: Bool = false) -> String {
        let dash = dashed ? " stroke-dasharray=\"5 4\"" : ""
        return "<line x1=\"\(n(x1))\" y1=\"\(n(y1))\" x2=\"\(n(x2))\" y2=\"\(n(y2))\" stroke=\"\(paint(color))\"\(dash)/>"
    }
    static func path(_ commands: [OutlineCommand], x: Double, y: Double, scale: Double, fill: String? = nil, opacity: Double = 1) -> String {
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
        return "<path d=\"\(d)\" transform=\"translate(\(n(x)) \(n(y))) scale(\(scale) \(-scale))\" fill=\"\(fill ?? paint("#192e3d"))\" fill-rule=\"nonzero\"\(opacity == 1 ? "" : " fill-opacity=\"\(SVG.n(opacity))\"")/>"
    }
}

extension TypographyRenderer {
    struct ShapedRow {
        let font: FontSnapshot
        let run: ShapedRun
        let em: Double
        let label: String
        let lineHeight: Double?
        /// The role or named instance, where the row has one.
        var role = ""
        var coordinates: [AxisCoordinate] = []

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
        func oneFont(_ key: ShapingKey) throws -> FontSnapshot {
            guard d.fonts == nil, let ref = d.font, d.roles == nil, d.superfamily == nil else {
                throw TypographyError.invalidRequest("Expected one exact font.")
            }
            return try resolve(ref, FontEvidence(runs: [key]))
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
            let key = try sampleOr(request.profile == .pangram ? "sample.pangram.en" : "sample.mixed-case")
            let font = try oneFont(key)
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
            let key = try sampleOr("sample.mixed-case")
            let fonts = try refs.map { try resolve($0, FontEvidence(runs: [key])) }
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
            rows = try fonts.map { try row($0, key, em, $0.family + " / " + $0.style) }
        case .waterfall:
            guard p.emSize == nil, let sizes = d.sizes, (2...12).contains(sizes.count),
                  sizes.allSatisfy(validSize),
                  zip(sizes, sizes.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
                throw TypographyError.invalidRequest("waterfall requires 2...12 strictly increasing px sizes.")
            }
            let key = try sampleOr("sample.pangram.en"), font = try oneFont(key)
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
                let key = try role.sample.resolved()
                let font = try resolve(role.font, FontEvidence(runs: [key]))
                var made = try row(font, key, role.size, role.role + " / " + font.family, role.lineHeight)
                made.role = role.role
                return made
            }
            title = "Type scale"
        default:
            throw TypographyError.invalidRequest("Profile does not accept a shaped sample.")
        }
        return try renderRows(rows, title: title, profile: request.profile, group: d.superfamily)
    }

    private func renderRows(_ rows: [ShapedRow], title: String, profile: SpecimenProfile, group: String? = nil) throws -> String {
        var segments = 0
        for row in rows {
            for glyph in row.run.glyphs {
                segments += glyph.outline.count
                guard segments <= 100_000 else { throw TypographyError.resourceLimit("Rendered run outlines") }
            }
        }
        if SheetFinish.isRefined { return try refinedRows(rows, profile: profile, group: group) }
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

extension TypographyRenderer {
    private func atlasOrGeometry(_ request: SpecimenRequest) throws -> String {
        let d = request.data, p = request.properties
        guard d.scalars == nil, d.sample == nil, d.sizes == nil, d.roles == nil,
              d.superfamily == nil, d.probe == nil, p.columns == nil, p.showCodepoints == nil else {
            throw TypographyError.invalidRequest("Unexpected atlas/geometry fields.")
        }
        let em = p.emSize ?? (request.profile == .unicodeBlock ? 42 : 300)
        guard em.isFinite, (16...512).contains(em) else {
            throw TypographyError.invalidRequest("emSize 16...512 px.")
        }
        switch request.profile {
        case .unicodeBlock:
            guard let ref = d.font, d.fonts == nil, d.glyph == nil, let id = d.block, d.blocks == nil,
                  d.unicodeVersion == UnicodeRepertoire.version, p.normalization == nil, p.showHandles == nil else {
                throw TypographyError.invalidRequest("unicode-block requires font, block and pinned Unicode version.")
            }
            let block = try UnicodeRepertoire.block(id), page = p.page ?? 1, rows = p.rowsPerPage ?? 8
            let scalars = try block.page(page, rows: rows).filter(block.isEligible).map(ScalarCode.canonical)
            return try unicodeAtlas(font: resolve(ref, scalars: scalars), block: block, page: page, rows: rows, em: em)
        case .coverageMatrix:
            guard d.font == nil, d.glyph == nil, d.block == nil,
                  d.unicodeVersion == UnicodeRepertoire.version, let refs = d.fonts,
                  let ids = d.blocks, (1...24).contains(ids.count), Set(ids).count == ids.count,
                  p.emSize == nil, p.page == nil, p.rowsPerPage == nil, p.normalization == nil, p.showHandles == nil else {
                throw TypographyError.invalidRequest("coverage-matrix requires fonts, distinct blocks and pinned Unicode version.")
            }
            let blocks = try ids.map(UnicodeRepertoire.block)
            return try coverageMatrix(fonts: resolveDistinct(refs, minimum: 1, FontEvidence(blocks: ids)), blocks: blocks)
        case .outlinePoints:
            guard let ref = d.font, d.fonts == nil, let code = d.glyph,
                  d.block == nil, d.blocks == nil, d.unicodeVersion == nil,
                  p.page == nil, p.rowsPerPage == nil, p.normalization == nil else {
                throw TypographyError.invalidRequest("outline-points requires font and glyph.")
            }
            return try outlineStudy(font: resolve(ref, scalars: [code]), scalar: code, em: em, showHandles: p.showHandles ?? true)
        case .proportions:
            guard d.font == nil, let refs = d.fonts, let code = d.glyph,
                  d.block == nil, d.blocks == nil, d.unicodeVersion == nil,
                  p.page == nil, p.rowsPerPage == nil, p.showHandles == nil else {
                throw TypographyError.invalidRequest("proportions requires fonts and glyph.")
            }
            return try proportions(fonts: resolveDistinct(refs, minimum: 2, FontEvidence(scalars: [code])), scalar: code, target: em,
                                   normalization: p.normalization ?? .equalEm)
        default:
            throw TypographyError.profileNotImplemented(request.profile)
        }
    }

    private func resolveDistinct(_ refs: [FontReference], minimum: Int, _ evidence: FontEvidence) throws -> [FontSnapshot] {
        guard (minimum...8).contains(refs.count) else { throw TypographyError.invalidRequest("Invalid font count.") }
        for (i, ref) in refs.enumerated() {
            guard !refs.prefix(i).contains(ref) else { throw TypographyError.invalidRequest("Duplicate font.") }
        }
        return try refs.map { try resolve($0, evidence) }
    }

    private func unicodeAtlas(font: FontSnapshot, block: UnicodeBlock, page: Int, rows: Int, em: Double) throws -> String {
        let range = try block.page(page, rows: rows)
        let required = range.filter(block.isEligible).map(ScalarCode.canonical)
        guard Set(required).isSubset(of: Set(font.inspectedScalars)) else {
            throw TypographyError.invalidSnapshot("Atlas page requires every eligible scalar to be inspected.")
        }
        let glyphs = Dictionary(uniqueKeysWithValues: font.glyphs.map { ($0.scalar, $0) })
        let scale = em / Double(font.unitsPerEm)
        var top = em, bottom = 0.0, inkWidth = em, outlineCount = 0
        for code in required {
            guard let glyph = glyphs[code] else { continue }
            outlineCount += glyph.outline.count
            if let b = glyph.bounds {
                top = max(top, b.maxY * scale); bottom = min(bottom, b.minY * scale)
                inkWidth = max(inkWidth, (b.maxX - b.minX) * scale)
            }
        }
        guard outlineCount <= 100_000 else { throw TypographyError.resourceLimit("Atlas outlines.") }
        if SheetFinish.isRefined {
            return try refinedAtlas(font: font, block: block, range: Array(range), page: page, pages: block.pageCount(rows: rows), em: em)
        }
        let cw = max(76, inkWidth + 18), ch = max(90, top - bottom + 42)
        let rowCount = (range.count + 15) / 16
        let width = 112 + 16 * cw, height = 154 + Double(rowCount) * ch
        try checkCanvas(width, height)
        let title = block.name + " / " + font.family
        let pages = (Int(block.last - block.first + 1) + rows * 16 - 1) / (rows * 16)
        let mapped = required.filter { glyphs[$0] != nil }.count
        var body = SVG.boundedLabel(26, 34, title, size: 23, maxWidth: width - 52)
        body += SVG.label(26, 58, "Unicode " + UnicodeRepertoire.version + " • " + font.style + " • page \(page)/\(pages) • \(mapped)/\(required.count) eligible page positions mapped • em \(SVG.n(em)) px", size: 13, color: "#526473")
        body += SVG.label(26, 82, "Ink = mapped  |  Empty = mapped without outline  |  Missing = unmapped  |  Reserved = unassigned  |  Excluded = nonprinting", size: 12, color: "#526473")
        for column in 0..<16 {
            body += SVG.label(80 + Double(column) * cw + cw / 2 - 4, 115, String(column, radix: 16, uppercase: true), size: 14)
        }
        for (i, value) in range.enumerated() {
            let code = ScalarCode.canonical(value), column = i % 16, row = i / 16
            let x = 80 + Double(column) * cw, y = 124 + Double(row) * ch
            if column == 0 { body += SVG.label(18, y + ch / 2, code, size: 12, color: "#526473") }
            let glyph = glyphs[code]
            let state: String
            if block.isNonprinting(value) { state = "excluded" }
            else if !block.isEligible(value) { state = "reserved" }
            else if let glyph { state = glyph.outline.isEmpty ? "empty" : "mapped" }
            else { state = "missing" }
            let fill = switch state {
            case "mapped": "#F0F5F1"
            case "empty": "#E9F1F4"
            case "missing": "#FAE8DB"
            default: "#EEECEA"
            }
            body += "<g data-codepoint=\"\(code)\" data-state=\"\(state)\">"
            body += SVG.rect(x + 2, y + 2, cw - 4, ch - 4, fill: fill, stroke: "#d8dfdf")
            if state == "mapped", let glyph, let b = glyph.bounds {
                let origin = x + cw / 2 - (b.minX + b.maxX) * scale / 2
                body += SVG.path(glyph.outline, x: origin, y: y + 9 + top, scale: scale)
            } else {
                body += SVG.label(x + 8, y + 28, state.capitalized, size: 11, color: state == "missing" ? "#8e482d" : "#526473")
            }
            body += SVG.label(x + 8, y + ch - 11, code, size: 11, color: "#526473")
            body += "</g>"
        }
        return SVG.document(width, height, title: title, body: body)
    }

    private func coverageMatrix(fonts: [FontSnapshot], blocks: [UnicodeBlock]) throws -> String {
        if SheetFinish.isRefined { return try refinedCoverage(fonts: fonts, blocks: blocks) }
        let nameWidth = 296.0, cw = 176.0, ch = 67.0
        let width = max(760, 54 + nameWidth + Double(fonts.count) * cw), height = 166 + Double(blocks.count) * ch
        try checkCanvas(width, height)
        let title = "Unicode coverage / cmap"
        var body = SVG.label(26, 34, title, size: 23)
        body += SVG.label(26, 58, "Unicode \(UnicodeRepertoire.version) • \(UnicodeRepertoire.policy) • mapped / eligible; not shaping or language support", size: 13, color: "#526473")
        for (i, font) in fonts.enumerated() {
            let x = 26 + nameWidth + Double(i) * cw
            body += SVG.boundedLabel(x + 9, 91, font.family, size: 14, maxWidth: cw - 20)
            body += SVG.boundedLabel(x + 9, 110, font.style, size: 11, maxWidth: cw - 20, color: "#526473")
            body += SVG.boundedLabel(x + 9, 126, font.identity.ref, size: 10, maxWidth: cw - 20, color: "#526473")
        }
        for (row, block) in blocks.enumerated() {
            let y = 136 + Double(row) * ch
            body += SVG.boundedLabel(26, y + 25, block.name, size: 14, maxWidth: nameWidth - 16)
            body += SVG.label(26, y + 45, "\(block.denominator) eligible • \(ScalarCode.canonical(block.first))–\(ScalarCode.canonical(block.last))", size: 11, color: "#526473")
            for (i, font) in fonts.enumerated() {
                guard font.unicodeVersion == UnicodeRepertoire.version,
                      let proof = font.blockCoverage?.first(where: { $0.block == block.id }) else {
                    throw TypographyError.invalidSnapshot("Missing complete cmap inventory: " + font.identity.ref + " / " + block.id)
                }
                let x = 26 + nameWidth + Double(i) * cw
                let fraction = Double(proof.mapped.count) / Double(block.denominator)
                let percent = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), fraction * 100)
                body += "<g data-block=\"\(block.id)\" data-font=\"\(SVG.escape(font.identity.ref))\" data-mapped=\"\(proof.mapped.count)\" data-eligible=\"\(block.denominator)\">"
                body += SVG.rect(x + 2, y + 2, cw - 4, ch - 4, fill: "#f5f4ed", stroke: "#d8dfdf")
                body += SVG.label(x + 10, y + 23, percent + "%", size: 15)
                body += SVG.label(x + 10, y + 40, "\(proof.mapped.count) / \(block.denominator)", size: 11, color: "#526473")
                body += SVG.rect(x + 10, y + 48, cw - 20, 7, fill: "#e5ded2", stroke: "none")
                if fraction > 0 { body += SVG.rect(x + 10, y + 48, (cw - 20) * fraction, 7, fill: "#087b78", stroke: "none") }
                body += "</g>"
            }
        }
        return SVG.document(width, height, title: title, body: body)
    }

    private func inkGlyph(_ font: FontSnapshot, _ scalar: String) throws -> (SnapshotGlyph, FontBounds) {
        _ = try ScalarCode.parse(scalar)
        guard let glyph = font.glyphs.first(where: { $0.scalar == scalar }), let b = glyph.bounds,
              !glyph.outline.isEmpty else { throw TypographyError.glyphUnavailable(scalar) }
        return (glyph, b)
    }

    private func outlineStudy(font: FontSnapshot, scalar: String, em: Double, showHandles: Bool) throws -> String {
        let (glyph, bounds) = try inkGlyph(font, scalar)
        let allPoints = glyph.outline.flatMap(\.points)
        guard allPoints.count <= 2048 else { throw TypographyError.resourceLimit("Outline study points.") }
        if SheetFinish.isRefined { return try refinedOutline(font: font, glyph: glyph, bounds: bounds, em: em, showHandles: showHandles) }
        let minX = min(bounds.minX, allPoints.map(\.x).min() ?? bounds.minX)
        let maxX = max(bounds.maxX, allPoints.map(\.x).max() ?? bounds.maxX)
        let minY = min(bounds.minY, allPoints.map(\.y).min() ?? bounds.minY)
        let maxY = max(bounds.maxY, allPoints.map(\.y).max() ?? bounds.maxY)
        let s = em / Double(font.unitsPerEm)
        let width = max(620, (maxX - minX) * s + 160), height = max(360, (maxY - minY) * s + 190)
        try checkCanvas(width, height)
        let ox = width / 2 - (minX + maxX) * s / 2, baseline = 108 + maxY * s
        func position(_ p: FontPoint) -> (Double, Double) { (ox + p.x * s, baseline - p.y * s) }
        func marker(_ p: FontPoint, control: Bool) -> String {
            let (x, y) = position(p)
            if control { return SVG.rect(x - 3, y - 3, 6, 6, fill: "#fffcf6", stroke: "#b86f39") }
            return "<circle cx=\"\(SVG.n(x))\" cy=\"\(SVG.n(y))\" r=\"3.5\" fill=\"\(SVG.paint("#fffcf6"))\" stroke=\"\(SVG.paint("#087b78"))\"/>"
        }
        func handle(_ a: FontPoint, _ b: FontPoint) -> String {
            let (x, y) = position(a), (xx, yy) = position(b)
            return SVG.line(x, y, xx, yy, color: "#b86f39", dashed: true)
        }
        var markers = "", handles = "", vertices = 0, controls = 0, contours = 0
        var previous: FontPoint?
        for command in glyph.outline {
            switch command.kind {
            case .move, .line:
                let end = command.points[0]
                markers += marker(end, control: false); vertices += 1
                if command.kind == .move { contours += 1 }
                previous = end
            case .quadratic, .cubic:
                let points = command.points
                if let previous, showHandles {
                    let polygon = [previous] + points
                    for (a, b) in zip(polygon, polygon.dropFirst()) { handles += handle(a, b) }
                    for control in points.dropLast() { markers += marker(control, control: true) }
                }
                controls += points.count - 1
                let end = points[points.count - 1]
                markers += marker(end, control: false); vertices += 1; previous = end
            case .close: previous = nil
            }
        }
        let title = "Outline study / " + font.family
        var body = SVG.boundedLabel(26, 34, title, size: 23, maxWidth: width - 52)
        body += SVG.label(26, 58, "\(scalar) • glyph ID \(glyph.glyphID) • UPM \(font.unitsPerEm)", size: 13, color: "#526473")
        body += SVG.label(26, 81, showHandles ? "Circles: segment endpoints   Squares: controls   Dashed: control polygon" : "Circles: segment endpoints   Control polygons hidden", size: 12, color: "#526473")
        body += SVG.path(glyph.outline, x: ox, y: baseline, scale: s)
        body += handles + markers
        body += SVG.label(26, height - 38, "\(contours) contours • \(vertices) endpoint occurrences • \(controls) control occurrences", size: 12)
        body += SVG.label(26, height - 20, "Decomposed path segments; implicit TrueType points may be reconstructed.", size: 11, color: "#526473")
        return SVG.document(width, height, title: title, body: body)
    }

    private func proportions(fonts: [FontSnapshot], scalar: String, target: Double,
                             normalization: ProportionNormalization) throws -> String {
        var entries: [(font: FontSnapshot, glyph: SnapshotGlyph, bounds: FontBounds, scale: Double)] = []
        var top = 0.0, bottom = 0.0, widths: [Double] = [], commands = 0
        for font in fonts {
            let (glyph, b) = try inkGlyph(font, scalar)
            let divisor: Double?
            switch normalization {
            case .equalEm: divisor = Double(font.unitsPerEm)
            case .inkHeight: divisor = b.maxY - b.minY
            case .capHeight: divisor = font.capHeight
            case .xHeight: divisor = font.xHeight
            }
            guard let divisor, divisor > 0 else {
                throw TypographyError.invalidSnapshot("Normalization metric unavailable: " + font.identity.ref)
            }
            let scale = target / divisor
            commands += glyph.outline.count
            top = max(top, b.maxY * scale); bottom = min(bottom, b.minY * scale)
            widths.append(max(224, (max(glyph.advance, b.maxX) - min(0, b.minX)) * scale + 36))
            entries.append((font, glyph, b, scale))
        }
        guard commands <= 100_000 else { throw TypographyError.resourceLimit("Proportion outlines.") }
        if SheetFinish.isRefined { return try refinedProportions(entries, scalar: scalar, target: target, normalization: normalization) }
        let width = max(560, 52 + widths.reduce(0, +)), height = max(320, top - bottom + 194)
        try checkCanvas(width, height)
        let baseline = 102 + top, title = "Optical comparison / " + scalar
        var body = SVG.label(26, 34, title, size: 23)
        body += SVG.label(26, 58, "\(normalization.rawValue) • target \(SVG.n(target)) px • common baseline • measured ink and advance", size: 13, color: "#526473")
        body += SVG.line(26, baseline, width - 26, baseline, color: "#6c9e9a", dashed: true)
        var x = 26.0
        for (e, cw) in zip(entries, widths) {
            let b = e.bounds, s = e.scale, g = e.glyph
            let left = min(0, b.minX), right = max(g.advance, b.maxX)
            let ox = x + cw / 2 - (left + right) * s / 2
            body += SVG.rect(ox + b.minX * s, baseline - b.maxY * s, (b.maxX - b.minX) * s, (b.maxY - b.minY) * s, fill: "none", stroke: "#c27c3e")
            body += SVG.path(g.outline, x: ox, y: baseline, scale: s)
            let metricsY = height - 70
            body += SVG.boundedLabel(x + 8, metricsY, e.font.family + " / " + e.font.style, size: 13, maxWidth: cw - 16)
            body += SVG.label(x + 8, metricsY + 18, "Effective em \(SVG.n(Double(e.font.unitsPerEm) * s)) px", size: 11, color: "#526473")
            body += SVG.label(x + 8, metricsY + 34, "Ink \(SVG.n((b.maxX-b.minX)*s)) × \(SVG.n((b.maxY-b.minY)*s)) px", size: 11, color: "#526473")
            body += SVG.label(x + 8, metricsY + 50, "Advance \(SVG.n(g.advance*s)) px", size: 11, color: "#526473")
            x += cw
        }
        return SVG.document(width, height, title: title, body: body)
    }
}

extension TypographyRenderer {
    private func analyticalStudy(_ request: SpecimenRequest) throws -> String {
        let d = request.data, p = request.properties
        guard let ref = d.font, d.fonts == nil, d.glyph == nil, d.sizes == nil, d.roles == nil,
              d.superfamily == nil, d.block == nil, d.blocks == nil, d.unicodeVersion == nil, d.probe == nil,
              p.columns == nil, p.showCodepoints == nil, p.page == nil, p.rowsPerPage == nil,
              p.normalization == nil, p.showHandles == nil else {
            throw TypographyError.invalidRequest("Unexpected analytical study fields.")
        }
        let em = p.emSize ?? (request.profile == .spacing ? 150 : 78)
        guard em.isFinite, (16...512).contains(em) else {
            throw TypographyError.invalidRequest("emSize 16...512 px.")
        }
        if request.profile == .spacing {
            guard d.sample == nil, d.samples == nil, d.trials == nil, let scalars = d.scalars,
                  (1...8).contains(scalars.count), Set(scalars).count == scalars.count else {
                throw TypographyError.invalidRequest("spacing requires 1...8 distinct scalars.")
            }
            return try spacingStudy(font: resolve(ref, scalars: scalars), scalars: scalars, em: em)
        }
        let font = try resolve(ref)
        guard d.scalars == nil, let inventory = font.layoutFeatures else {
            throw TypographyError.invalidSnapshot("Feature studies require complete face-level layout inventory.")
        }
        let samples: [TextSample], trials: [FeatureTrial]
        switch request.profile {
        case .kerningPairs, .ligatures, .diacritics:
            guard d.sample == nil, d.trials == nil, let supplied = d.samples, (1...6).contains(supplied.count) else {
                throw TypographyError.invalidRequest("Expected 1...6 explicit samples.")
            }
            samples = supplied; trials = OpenTypeStudy.trials(for: request.profile)
        case .numeralStyles:
            guard d.samples == nil, d.trials == nil else { throw TypographyError.invalidRequest("Expected one numeral sample.") }
            samples = [d.sample ?? TextSample(kind: .text, value: "0123456789")]
            trials = OpenTypeStudy.trials(for: request.profile)
        case .featureProof:
            guard d.samples == nil, let sample = d.sample, let supplied = d.trials,
                  (2...6).contains(supplied.count) else { throw TypographyError.invalidRequest("Expected one sample and 2...6 trials.") }
            samples = [sample]; trials = supplied
        default: throw TypographyError.profileNotImplemented(request.profile)
        }
        guard Set(trials.map(\.label)).count == trials.count,
              trials.allSatisfy({ (1...60).contains($0.label.utf8.count) }) else {
            throw TypographyError.invalidRequest("Expected distinct bounded trial labels.")
        }
        var canonical: [[FeatureSetting]] = []
        for trial in trials {
            try FeatureSetting.validate(trial.features)
            let sorted = trial.features.sorted { $0.tag < $1.tag }
            guard !canonical.contains(sorted) else { throw TypographyError.invalidRequest("Duplicate trial settings.") }
            canonical.append(sorted)
        }
        var groups: [[ShapedRun]] = []
        var keys: [ShapingKey] = []
        for sample in samples {
            let key = try sample.resolved()
            guard key.text.utf8.count <= 96, !keys.contains(where: { $0.matches(key) }) else {
                throw TypographyError.invalidRequest("Invalid or duplicate analytical sample.")
            }
            keys.append(key)
            if request.profile == .kerningPairs {
                guard key.text.unicodeScalars.count == 2,
                      key.text.unicodeScalars.allSatisfy({ scalar in
                          switch scalar.properties.generalCategory {
                          case .nonspacingMark, .spacingMark, .enclosingMark, .spaceSeparator, .lineSeparator, .paragraphSeparator,
                               .control, .format, .surrogate, .privateUse, .unassigned: false
                          default: true
                          }
                      }) else { throw TypographyError.invalidRequest("Expected two non-mark, non-space scalars.") }
            }
            if request.profile == .diacritics {
                guard key.text.unicodeScalars.contains(where: {
                    [.nonspacingMark, .spacingMark, .enclosingMark].contains($0.properties.generalCategory)
                }) else { throw TypographyError.invalidRequest("Diacritic study requires literal combining mark.") }
            }
            if request.profile == .numeralStyles {
                guard key.text.utf8.contains(where: { (48...57).contains($0) }) else {
                    throw TypographyError.invalidRequest("Numeral study requires decimal digits.")
                }
            }
            var group: [ShapedRun] = []
            for trial in trials {
                let key = try sample.resolved(features: trial.features)
                guard let run = font.shapedRuns?.first(where: { $0.key.matches(key) }),
                      run.glyphs.contains(where: { !$0.outline.isEmpty }) else {
                    throw TypographyError.shapedRunUnavailable(font.identity.ref + " / " + trial.label)
                }
                group.append(run)
            }
            groups.append(group)
        }
        return try renderFeatureStudy(font: font, profile: request.profile, inventory: inventory, trials: trials, groups: groups, em: em)
    }

    private func spacingStudy(font: FontSnapshot, scalars: [String], em: Double) throws -> String {
        let s = em / Double(font.unitsPerEm)
        var glyphs: [SnapshotGlyph] = [], left = 0.0, right = em
        var top = max(0, font.ascender * s), bottom = min(0, font.descender * s)
        for scalar in scalars {
            _ = try ScalarCode.parse(scalar)
            guard let glyph = font.glyphs.first(where: { $0.scalar == scalar }) else {
                throw TypographyError.glyphUnavailable(scalar)
            }
            glyphs.append(glyph)
            right = max(right, glyph.advance * s)
            if let b = glyph.bounds {
                left = min(left, b.minX * s); right = max(right, b.maxX * s)
                top = max(top, b.maxY * s); bottom = min(bottom, b.minY * s)
            }
        }
        if SheetFinish.isRefined { return try refinedSpacing(font: font, glyphs: glyphs, em: em) }
        let cw = max(214, right - left + 40)
        let width = max(680, 48 + cw * Double(glyphs.count)), height = max(320, top - bottom + 226)
        try checkCanvas(width, height)
        let title = "Spacing study / " + font.family
        var body = SVG.boundedLabel(24, 34, title, size: 23, maxWidth: width - 48)
        body += SVG.label(24, 58, "Independent glyph metrics • UPM \(font.unitsPerEm) • em \(SVG.n(em)) px • signed bearings in font units", size: 12, color: "#526473")
        let baseline = 110 + top, advanceY = baseline - bottom + 24
        for (i, glyph) in glyphs.enumerated() {
            let x = 24 + Double(i) * cw, ox = x + 20 - left
            body += "<g data-codepoint=\"\(glyph.scalar)\" data-advance=\"\(SVG.n(glyph.advance))\">"
            body += SVG.label(x + 10, 87, glyph.scalar + " / glyph \(glyph.glyphID)", size: 13)
            body += SVG.rect(x + 2, 98, cw - 4, top - bottom + 42, fill: "#f5f4ed", stroke: "#d8dfdf")
            body += SVG.line(x + 8, baseline, x + cw - 8, baseline, color: "#6c9e9a", dashed: true)
            body += SVG.line(ox, 101, ox, advanceY, color: "#6c9e9a")
            body += SVG.line(ox + glyph.advance * s, 101, ox + glyph.advance * s, advanceY, color: "#6c9e9a")
            body += SVG.line(ox, advanceY, ox + glyph.advance * s, advanceY, color: "#087b78")
            if let b = glyph.bounds {
                body += SVG.rect(ox + b.minX * s, baseline - b.maxY * s,
                                 (b.maxX - b.minX) * s, (b.maxY - b.minY) * s, fill: "none", stroke: "#c27c3e")
                body += SVG.path(glyph.outline, x: ox, y: baseline, scale: s)
                body += SVG.label(x + 10, height - 61, "Ink width  \(SVG.n(b.maxX-b.minX))", size: 12)
                body += SVG.label(x + 10, height - 43, "Left bearing  \(SVG.n(b.minX))", size: 12)
                body += SVG.label(x + 10, height - 25, "Right bearing  \(SVG.n(glyph.advance-b.maxX))", size: 12)
            } else {
                body += SVG.label(x + 10, height - 43, "Mapped without ink bounds", size: 12, color: "#526473")
            }
            body += SVG.label(x + 10, height - 79, "Advance  \(SVG.n(glyph.advance))", size: 12, color: "#087b78")
            body += "</g>"
        }
        return SVG.document(width, height, title: title, body: body)
    }

    private func renderFeatureStudy(font: FontSnapshot, profile: SpecimenProfile, inventory: LayoutFeatureInventory,
                                    trials: [FeatureTrial], groups: [[ShapedRun]], em: Double) throws -> String {
        if SheetFinish.isRefined {
            guard groups.flatMap({ $0 }).flatMap(\.glyphs).reduce(0, { $0 + $1.outline.count }) <= 100_000 else { throw TypographyError.resourceLimit("Feature study outlines.") }
            return try refinedFeatures(font: font, profile: profile, inventory: inventory, trials: trials, groups: groups, em: em)
        }
        let scale = em / Double(font.unitsPerEm)
        let dimensions = groups.map { group in group.map {
            ShapedRow(font: font, run: $0, em: em, label: "", lineHeight: nil).extent()
        }}
        let widest = dimensions.flatMap { $0 }.map { $0.right - $0.left }.max() ?? 0
        let cw = max(360, widest + 38), width = 48 + Double(trials.count) * cw
        let featureRows = max(1, ((trials.map { $0.features.count }.max() ?? 0) + 2) / 3)
        let headerHeight = 94.0 + Double(featureRows - 1) * 15
        let isMarkStudy = profile == .diacritics
        let footerHeight = isMarkStudy ? 104.0 : 88.0
        let groupHeights = dimensions.map { group in
            (group.map(\.top).max() ?? 0) - (group.map(\.bottom).min() ?? 0) + headerHeight + footerHeight
        }
        let height = 114 + groupHeights.reduce(0,+)
        try checkCanvas(width, height)
        let commandCount = groups.flatMap { $0 }.flatMap(\.glyphs).reduce(0) { $0 + $1.outline.count }
        guard commandCount <= 100_000 else { throw TypographyError.resourceLimit("Feature study outlines.") }
        let name: String = switch profile {
        case .kerningPairs: "Kerning comparison"
        case .ligatures: "Ligature study"
        case .numeralStyles: "Numeral styles"
        case .diacritics: "Diacritic positioning"
        default: "OpenType feature proof"
        }
        let title = name + " / " + font.family
        var body = SVG.boundedLabel(24, 34, title, size: 23, maxWidth: width - 48)
        body += SVG.label(24, 57, "Exact shaped outlines • em \(SVG.n(em)) px • advances in font units • first trial = reference", size: 12, color: "#526473")
        body += SVG.label(24, 77, "S = GSUB · P = GPOS · K = kern table · – = not listed; no observed difference is not proof of unavailability.", size: 12, color: "#526473")
        func advance(_ run: ShapedRun) -> Double { run.glyphs.reduce(0) { $0 + $1.xAdvance } }
        func effect(_ reference: ShapedRun, _ run: ShapedRun) -> String {
            if reference.glyphs.map(\.glyphID) != run.glyphs.map(\.glyphID) || reference.glyphs.map(\.cluster) != run.glyphs.map(\.cluster) { return "Glyph sequence changed" }
            for (a,b) in zip(reference.glyphs,run.glyphs) {
                if a.xAdvance != b.xAdvance || a.xOffset != b.xOffset || a.yOffset != b.yOffset { return "Position changed" }
            }
            return "No observed difference"
        }
        var y = 100.0
        for (groupIndex, group) in groups.enumerated() {
            let extents = dimensions[groupIndex], top = extents.map { $0.top }.max() ?? 0, bottom = extents.map { $0.bottom }.min() ?? 0
            let gh = groupHeights[groupIndex], baseline = y + headerHeight + top
            let key = group[0].key, codes = key.text.unicodeScalars.map { ScalarCode.canonical($0.value) }.joined(separator: " ")
            body += "<g data-sample=\"\(SVG.escape(key.text))\" data-sample-index=\"\(groupIndex)\"><title>\(SVG.escape(codes))</title>"
            body += SVG.boundedLabel(24, y + 19, "Sample: " + key.text + "  /  " + codes, size: 13, maxWidth: width - 48)
            for (i, run) in group.enumerated() {
                let x = 24 + Double(i) * cw, origin = x + 18 - extents[i].left
                let t = trials[i], a = advance(run), delta = a - advance(group[0])
                let summary = i == 0 ? "Reference" : effect(group[0],run)
                let settings = run.key.features ?? []
                let tags = settings.map { "\($0.tag)=\($0.value)" }.joined(separator: ",")
                let ids = run.glyphs.map { String($0.glyphID) }.joined(separator: ",")
                body += "<g data-trial=\"\(i)\" data-settings=\"\(SVG.escape(tags))\" data-advance=\"\(SVG.n(a))\" data-glyph-ids=\"\(ids)\" data-effect=\"\(summary)\">"
                body += SVG.rect(x + 2, y + 30, cw - 4, gh - 42, fill: "#f5f4ed", stroke: "#d8dfdf")
                body += SVG.boundedLabel(x + 12, y + 52, t.label, size: 15, maxWidth: cw - 24)
                if settings.isEmpty { body += SVG.label(x + 12, y + 72, "Default feature settings", size: 11, color: "#526473") }
                for (j, f) in settings.enumerated() {
                    let fx = x + 12 + Double(j % 3) * ((cw - 24) / 3), fy = y + 72 + Double(j / 3) * 15
                    let source = inventory.sources(f.tag)
                    let short = source == "not listed" ? "–" : source.replacingOccurrences(of: "GSUB", with: "S").replacingOccurrences(of: "GPOS", with: "P").replacingOccurrences(of: "kern table", with: "K")
                    body += "<g><title>\(SVG.escape(f.tag + "=" + String(f.value) + " / " + source))</title>"
                    body += SVG.label(fx, fy, "\(f.tag)=\(f.value) \(short)", size: 10, color: "#526473") + "</g>"
                }
                body += SVG.line(x + 10, baseline, x + cw - 10, baseline, color: "#6c9e9a", dashed: true)
                var cursor = 0.0
                for glyph in run.glyphs {
                    body += "<g data-glyph-id=\"\(glyph.glyphID)\" data-cluster=\"\(glyph.cluster)\" data-x-advance=\"\(SVG.n(glyph.xAdvance))\" data-x-offset=\"\(SVG.n(glyph.xOffset))\" data-y-offset=\"\(SVG.n(glyph.yOffset))\">"
                    if !glyph.outline.isEmpty { body += SVG.path(glyph.outline, x: origin + (cursor + glyph.xOffset)*scale, y: baseline - glyph.yOffset*scale, scale: scale) }
                    body += "</g>"
                    cursor += glyph.xAdvance
                }
                let metricY = y + gh - (isMarkStudy ? 79 : 63)
                body += SVG.label(x + 12, metricY, summary, size: 13, color: i == 0 ? "#526473" : "#087b78")
                let glyphLabel = run.glyphs.count == 1 ? "glyph" : "glyphs"
                body += SVG.label(x + 12, metricY + 18, "\(run.glyphs.count) \(glyphLabel) · advance \(SVG.n(a))", size: 12)
                body += SVG.label(x + 12, metricY + 35, "Delta \(SVG.n(delta)) font units", size: 12)
                if isMarkStudy {
                    let ref = group[0]
                    if ref.glyphs.map(\.glyphID) == run.glyphs.map(\.glyphID), ref.glyphs.map(\.cluster) == run.glyphs.map(\.cluster) {
                        let dx = zip(ref.glyphs,run.glyphs).map { abs($0.0.xOffset - $0.1.xOffset) }.max() ?? 0
                        let dy = zip(ref.glyphs,run.glyphs).map { abs($0.0.yOffset - $0.1.yOffset) }.max() ?? 0
                        body += SVG.label(x + 12, metricY + 52, "Max offset delta |x| \(SVG.n(dx)) · |y| \(SVG.n(dy))", size: 12, color: "#526473")
                    } else {
                        body += SVG.label(x + 12, metricY + 52, "Offset delta not comparable: glyph sequence changed", size: 10, color: "#526473")
                    }
                }
                body += "</g>"
            }
            body += "</g>"
            y += gh
        }
        return SVG.document(width, height, title: title, body: body)
    }
}

extension TypographyRenderer {
    private func advancedStudy(_ request: SpecimenRequest) throws -> String {
        let d = request.data, p = request.properties
        guard let ref = d.font, d.fonts == nil, d.scalars == nil, d.glyph == nil, d.sizes == nil,
              d.roles == nil, d.superfamily == nil, d.block == nil, d.blocks == nil, d.unicodeVersion == nil,
              d.probe == nil, d.samples == nil, d.trials == nil, p.rowsPerPage == nil,
              p.normalization == nil, p.showHandles == nil else {
            throw TypographyError.invalidRequest("Unexpected advanced study fields.")
        }
        let font = try resolve(ref)
        let em = p.emSize ?? 64
        guard em.isFinite, (16...512).contains(em) else { throw TypographyError.invalidRequest("Invalid em size.") }
        if request.profile == .emojiAtlas {
            guard d.sample == nil, d.x == nil, d.y == nil, d.fixed == nil, d.instances == nil,
                  let group = d.emojiGroup, EmojiEvidence.groups.contains(group), d.emojiVersion == "17.0.0",
                  let evidence = font.emoji, evidence.group == group, evidence.version == d.emojiVersion,
                  evidence.page == (p.page ?? 1), evidence.pageSize == (p.pageSize ?? 24),
                  (1...8).contains(p.columns ?? 6),
                  font.identity.sha256 == "8376fee074649ece235faba0d157d851f3d93632f0540ad1165feba1aba9ba37" else {
                throw TypographyError.invalidRequest("Exact OpenMoji 17 catalogue page and color font required.")
            }
            if SheetFinish.isRefined { return try refinedEmoji(font, evidence, em, p.columns ?? 6, p.showCodepoints ?? false) }
            return try emojiPage(font, evidence, em, p.columns ?? 6, p.showCodepoints ?? true)
        }
        guard d.emojiGroup == nil, d.emojiVersion == nil, p.page == nil, p.pageSize == nil,
              p.columns == nil, p.showCodepoints == nil, let sample = d.sample,
              let inventory = font.variation else { throw TypographyError.invalidRequest("Variable face and sample required.") }
        let key = try sample.resolved()
        guard key.text.utf8.count <= 96 else { throw TypographyError.resourceLimit("Variable sample") }
        var rows: [ShapedRow] = []
        var columns = 1
        var title = "Variable font — \(font.family)"
        func add(_ coords: [AxisCoordinate], _ name: String = "") throws {
            let prefix = name.isEmpty ? "" : name + " — "
            guard let run = inventory.runs.first(where: { $0.coordinates == coords && $0.run.key.matches(key) }) else {
                throw TypographyError.shapedRunUnavailable("Exact variable coordinates")
            }
            let values = coords.map { coordinate in
                let raw = String(coordinate.value)
                let value = raw.hasSuffix(".0") ? String(raw.dropLast(2)) : raw
                return "\(coordinate.tag) \(value)"
            }.joined(separator: " · ")
            rows.append(.init(font: font, run: run.run, em: em, label: prefix + values, lineHeight: nil, role: name, coordinates: coords))
        }
        let fixed = d.fixed ?? []
        func checkSample(_ a: AxisSampling, max: Int) throws {
            guard (2...max).contains(a.values.count), Set(a.values).count == a.values.count,
                  !fixed.contains(where: { $0.tag == a.tag }) else { throw TypographyError.invalidRequest("Invalid axis samples.") }
        }
        switch request.profile {
        case .axisStrip:
            guard let x = d.x, d.y == nil, d.instances == nil else { throw TypographyError.invalidRequest("One axis required.") }
            try checkSample(x,max: 8)
            title += " / \(x.tag) strip"
            for value in x.values { try add(inventory.coordinates(fixed + [.init(tag: x.tag,value: value)])) }
        case .axisMatrix:
            guard let x = d.x, let y = d.y, x.tag != y.tag, d.instances == nil else {
                throw TypographyError.invalidRequest("Two distinct axes required.")
            }
            try checkSample(x,max: 5); try checkSample(y,max: 5)
            columns = x.values.count
            title += " / x: \(x.tag) · y: \(y.tag)"
            for yy in y.values { for xx in x.values {
                try add(inventory.coordinates(fixed + [.init(tag:x.tag,value:xx),.init(tag:y.tag,value:yy)]))
            }}
        case .namedInstances:
            guard d.x == nil, d.y == nil, d.fixed == nil else { throw TypographyError.invalidRequest("Named instances use exact fvar coordinates.") }
            let indices = d.instances ?? inventory.instances.map(\.index)
            guard (1...32).contains(indices.count), Set(indices).count == indices.count,
                  indices.allSatisfy({ inventory.instances.indices.contains($0) }) else {
                throw TypographyError.invalidRequest("Invalid named-instance selection.")
            }
            title += " / named instances"
            for index in indices {
                let instance = inventory.instances[index]
                try add(instance.coordinates,instance.name)
            }
        default: throw TypographyError.profileNotImplemented(request.profile)
        }
        if columns == 1 { return try renderRows(rows, title: title, profile: request.profile) }
        if SheetFinish.isRefined, let x = d.x, let y = d.y { return try refinedAxisMatrix(rows, columns: columns, x: x, y: y) }
        let extents = rows.map { $0.extent() }
        let left = extents.map { $0.left }.min() ?? 0, right = extents.map { $0.right }.max() ?? 0
        let up = extents.map { $0.top }.max() ?? 0, down = extents.map { $0.bottom }.min() ?? 0
        let labelWidth = Double(rows.map { $0.label.count }.max() ?? 0) * 9 + 30
        let cw = max(220,max(right-left+36,labelWidth)), ch = up-down+64
        let width = Double(columns)*cw+48, height = Double(rows.count/columns)*ch+86
        try checkCanvas(width,height)
        var body = SVG.boundedLabel(24,34,title,size:22,maxWidth:width-48)
        body += SVG.label(24,56,"Equal em · actual variable font contours",size:12)
        for (i,row) in rows.enumerated() {
            let x = 24+Double(i%columns)*cw, y = 72+Double(i/columns)*ch
            let baseline = y+36+up, scale = em/Double(font.unitsPerEm)
            body += SVG.rect(x,y,cw,ch,fill:"#f8faf9",stroke:"#d8dfdf")
            body += SVG.boundedLabel(x+12,y+20,row.label,size:12,maxWidth:cw-24)
            body += SVG.line(x+10,baseline,x+cw-10,baseline,color:"#c5d2d1")
            var cursor = 0.0
            for glyph in row.run.glyphs {
                if !glyph.outline.isEmpty {
                    body += SVG.path(glyph.outline,x:x+18-left+(cursor+glyph.xOffset)*scale,y:baseline-glyph.yOffset*scale,scale:scale)
                }
                cursor += glyph.xAdvance
            }
        }
        return SVG.document(width,height,title:title,body:body)
    }

    private func emojiPage(_ font: FontSnapshot, _ page: EmojiEvidence, _ em: Double, _ columns: Int, _ codes: Bool) throws -> String {
        let cw = max(180,em+36), ch = em+88
        let width = Double(columns)*cw+40, height = Double((page.entries.count+columns-1)/columns)*ch+116
        try checkCanvas(width,height)
        let title = "OpenMoji Color / \(page.group)"
        var body = SVG.boundedLabel(20,32,title,size:22,maxWidth:width-40)
        body += SVG.label(20,54,"17.0.0 · page \(page.page) / \((page.total+page.pageSize-1)/page.pageSize) · \(page.total) sequences",size:12)
        for (i,entry) in page.entries.enumerated() {
            let x = 20+Double(i%columns)*cw, y = 68+Double(i/columns)*ch
            let detail = entry.label + " — " + entry.sequence.joined(separator: " ")
            body += "<g><title>\(SVG.escape(detail))</title>"
            body += SVG.rect(x,y,cw,ch,fill:"#ffffff",stroke:"#d8dfdf")
            if entry.layers.isEmpty {
                body += SVG.label(x+12,y+em/2+12,"Unsupported sequence",size:12)
            } else {
                let minX = entry.layers.map { $0.bounds.minX }.min()!, maxX = entry.layers.map { $0.bounds.maxX }.max()!
                let minY = entry.layers.map { $0.bounds.minY }.min()!, maxY = entry.layers.map { $0.bounds.maxY }.max()!
                let scale = min(em / Double(font.unitsPerEm), em / max(1,max(maxX-minX,maxY-minY)))
                let ox = x+cw/2-(minX+maxX)*scale/2, oy = y+12+em/2+(minY+maxY)*scale/2
                // Color glyphs have dark contours, made for a light page.
                if SpecimenColors.current.isDark { body += SVG.plate(x+6,y+6,cw-12,em+12) }
                for layer in entry.layers {
                    let color = "#" + layer.rgba.prefix(3).map { String(format:"%02x",$0) }.joined()
                    body += SVG.path(layer.outline,x:ox,y:oy,scale:scale,fill:color,opacity:Double(layer.rgba[3])/255)
                }
            }
            body += SVG.boundedLabel(x+10,y+em+32,entry.label,size:12,maxWidth:cw-20)
            if codes { body += SVG.boundedLabel(x+10,y+em+49,entry.sequence.joined(separator:" "),size:10,maxWidth:cw-20) }
            body += SVG.label(x+10,y+em+66,entry.glyphID == nil ? "No COLRv0 glyph" : "COLRv0 / CPAL 0",size:10,color:"#526473")
            body += "</g>"
        }
        body += SVG.boundedLabel(20,height-18,"OpenMoji by HfG Schwäbisch Gmünd and contributors · CC BY-SA 4.0 · openmoji.org",size:11,maxWidth:width-40)
        return SVG.document(width,height,title:title,body:body)
    }
}
