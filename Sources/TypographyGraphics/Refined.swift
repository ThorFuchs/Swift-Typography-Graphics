import Foundation

/// The page of a refined specimen: elements are placed below the heading, and the page grows with them.
struct RefinedSheet {
    enum Anchor: String { case start, middle, end }
    /// Roles, named by the color of the light sheet that ``SpecimenColors`` maps.
    enum Paint: String {
        case page = "#fffcf6", ink = "#192e3d", quiet = "#526473", soft = "#f5f4ed", rule = "#d8dfdf", track = "#e5ded2"
        case accent = "#087b78", guide = "#6c9e9a", tint = "#e9f1f4", second = "#c27c3e"
        case missing = "#8e482d", missingTint = "#fae8db", none = "none"
    }

    static let padding = 28.0
    private(set) var body = ""
    private(set) var right = 0.0, bottom = 0.0
    /// Where the content starts.
    private(set) var top = padding
    let title: String
    var notes: [String] = []

    /// - Parameter heading: false where the specimen names itself elsewhere.
    init(_ title: String, _ subtitle: String? = nil, heading: Bool = true) {
        self.title = title
        guard heading, SheetFinish.current.showsTitle else { return }
        text(Self.padding, top + 13, title, size: 17, bold: true)
        top += 13
        if let subtitle, !subtitle.isEmpty {
            text(Self.padding, top + 20, subtitle, size: 13, .quiet)
            top += 20
        }
        top += 24
    }

    mutating func reach(_ x: Double, _ y: Double) { right = max(right, x); bottom = max(bottom, y) }

    mutating func text(_ x: Double, _ y: Double, _ value: String, size: Double, bold: Bool = false, _ color: Paint = .ink, _ anchor: Anchor = .start) {
        let w = InterMetrics.width(of: value, size: size, bold: bold)
        reach(anchor == .start ? x + w : anchor == .middle ? x + w / 2 : x, y + size * 0.24)
        body += "<text x=\"\(SVG.n(x))\" y=\"\(SVG.n(y))\" font-family=\"\(InterMetrics.fontFamily)\" font-size=\"\(Self.number(size))\""
            + (bold ? " font-weight=\"600\"" : "") + (anchor == .start ? "" : " text-anchor=\"\(anchor.rawValue)\"")
            + " fill=\"\(SVG.paint(color.rawValue))\">\(SVG.escape(value))</text>"
    }

    mutating func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, radius: Double = 0, _ fill: Paint) {
        guard w > 0, h > 0 else { return }
        reach(x + w, y + h)
        body += "<rect x=\"\(SVG.n(x))\" y=\"\(SVG.n(y))\" width=\"\(SVG.n(w))\" height=\"\(SVG.n(h))\""
            + (radius > 0 ? " rx=\"\(SVG.n(min(radius, w / 2, h / 2)))\"" : "") + " fill=\"\(SVG.paint(fill.rawValue))\" stroke=\"none\"/>"
    }

    mutating func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ color: Paint = .rule) {
        reach(max(x1, x2), max(y1, y2))
        body += SVG.line(x1, y1, x2, y2, color: color.rawValue)
    }

    mutating func dot(_ x: Double, _ y: Double, radius: Double, fill: Paint, stroke: Paint) {
        reach(x + radius, y + radius)
        body += "<circle cx=\"\(SVG.n(x))\" cy=\"\(SVG.n(y))\" r=\"\(SVG.n(radius))\" fill=\"\(SVG.paint(fill.rawValue))\" stroke=\"\(SVG.paint(stroke.rawValue))\"/>"
    }

    mutating func outline(_ commands: [OutlineCommand], x: Double, y: Double, scale: Double, _ color: Paint = .ink) {
        guard !commands.isEmpty else { return }
        body += SVG.path(commands, x: x, y: y, scale: scale, fill: SVG.paint(color.rawValue))
    }

    /// A shaped run whose pen starts at `x`.
    mutating func run(_ run: ShapedRun, x: Double, y: Double, scale: Double) {
        var cursor = 0.0
        for glyph in run.glyphs {
            outline(glyph.outline, x: x + (cursor + glyph.xOffset) * scale, y: y - glyph.yOffset * scale, scale: scale)
            cursor += glyph.xAdvance
        }
    }

    mutating func raw(_ markup: String) { body += markup }

    /// The document, with the notes drawn or only described.
    mutating func document() throws -> String {
        let width = max(right + Self.padding, 2 * Self.padding + 120).rounded(.up)
        if SheetFinish.current.showsNotes, !notes.isEmpty {
            var y = bottom + 26
            for line in notes.flatMap({ Self.wrapped($0, width: max(240, width - 2 * Self.padding), size: 11) }) {
                text(Self.padding, y, line, size: 11, .quiet)
                y += 15
            }
        }
        let w = max(right + Self.padding, width).rounded(.up), h = (bottom + Self.padding).rounded(.up)
        guard w.isFinite, h.isFinite, w <= 12_000, h <= 12_000 else {
            throw TypographyError.resourceLimit("Canvas exceeds 12000 px; select fewer glyphs or a smaller em.")
        }
        let desc = notes.isEmpty ? "" : "<desc>\(SVG.escape(notes.joined(separator: " ")))</desc>"
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(SVG.n(w))\" height=\"\(SVG.n(h))\" viewBox=\"0 0 \(SVG.n(w)) \(SVG.n(h))\" role=\"img\"><title>\(SVG.escape(title))</title>\(desc)<rect width=\"100%\" height=\"100%\" fill=\"\(SVG.paint(Paint.page.rawValue))\"/>\(body)</svg>\n"
    }

    /// A number for readers: at most one decimal, a real minus sign.
    static func number(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        return text.hasPrefix("-") ? "−" + text.dropFirst() : text
    }

    static func wrapped(_ text: String, width: Double, size: Double, bold: Bool = false) -> [String] {
        var lines: [String] = []
        for word in text.split(separator: " ").map(String.init) {
            if let last = lines.last, InterMetrics.width(of: last + " " + word, size: size, bold: bold) <= width {
                lines[lines.count - 1] = last + " " + word
            } else { lines.append(word) }
        }
        return lines.isEmpty ? [""] : lines
    }

    static func widest(_ texts: [String], size: Double, bold: Bool = false) -> Double {
        texts.map { InterMetrics.width(of: $0, size: size, bold: bold) }.max() ?? 0
    }
}

extension FontSnapshot {
    var fullName: String { style.isEmpty ? family : family + " " + style }
}

// MARK: Characters

extension TypographyRenderer {
    /// Ink above and below the baseline over all glyphs, in pixels.
    private func inkRange(_ glyphs: [(SnapshotGlyph?, Double)]) -> (up: Double, down: Double, width: Double) {
        let boxes = glyphs.compactMap { g, s in g?.bounds.map { ($0.maxY * s, -$0.minY * s, ($0.maxX - $0.minX) * s) } }
        return (max(0, boxes.map(\.0).max() ?? 0), max(0, boxes.map(\.1).max() ?? 0), boxes.map(\.2).max() ?? 0)
    }

    /// A glyph whose ink is centered on `x`, or the word that says why there is none.
    private func place(_ cell: Cell, x: Double, baseline: Double, scale: Double, middle: Double, in sheet: inout RefinedSheet) {
        if let glyph = cell.glyph, let b = glyph.bounds, !glyph.outline.isEmpty {
            sheet.outline(glyph.outline, x: x - (b.minX + b.maxX) / 2 * scale, y: baseline, scale: scale)
        } else if cell.glyph != nil {
            sheet.text(x, middle + 4, "Empty", size: 11, .quiet, .middle)
        } else {
            sheet.text(x, middle + 4, cell.inspected ? "Missing" : "Not checked", size: 11, .missing, .middle)
        }
    }

    func refinedGrid(_ cells: [Cell], columns: Int, em: Double, showCodes: Bool, probe: String?, isCard: Bool) throws -> String {
        let font = cells[0].font, scale = em / Double(font.unitsPerEm), pad = RefinedSheet.padding
        let ink = inkRange(cells.map { ($0.glyph, scale) })
        let hasGaps = cells.contains { $0.glyph?.outline.isEmpty ?? true }
        var sheet = RefinedSheet(font.fullName, probe.map { $0.replacingOccurrences(of: "-", with: " ").capitalizedFirst }, heading: !isCard)
        sheet.notes = ["Independent character outlines, not shaped, em \(RefinedSheet.number(em)) px."]
        let codes = showCodes ? RefinedSheet.widest(cells.map(\.scalar), size: 11) : 0
        let isTiled = showCodes && !isCard, gap = isTiled ? 8.0 : 0
        let cw = max(ink.width + (isTiled ? max(28, em * 0.3) : em * 0.36), codes + 20, hasGaps ? 84 : 0).rounded(.up)
        let air = isTiled ? 18.0 : (em * 0.2).rounded(), ch = (ink.up + ink.down + 2 * air + (showCodes ? 20 : 0)).rounded(.up)
        let rows = (cells.count + columns - 1) / columns
        let inset = isCard ? (em * 0.2).rounded() : 0, left = isTiled || isCard ? pad + inset : pad - (cw - ink.width) / 2 * 0.6
        let top = sheet.top + (isTiled || isCard ? inset : -air * 0.5)
        if isCard { sheet.rect(pad, sheet.top, Double(columns) * cw + 2 * inset, Double(rows) * ch + 2 * inset, radius: 16, .soft) }
        for (i, cell) in cells.enumerated() {
            let x = left + Double(i % columns) * (cw + gap), y = top + Double(i / columns) * (ch + gap)
            let isMissing = cell.glyph == nil
            if isTiled { sheet.rect(x, y, cw, ch, radius: 10, isMissing ? .missingTint : .soft) }
            place(cell, x: x + cw / 2, baseline: y + air + ink.up, scale: scale, middle: y + (ch - (showCodes ? 20 : 0)) / 2, in: &sheet)
            if showCodes { sheet.text(x + cw / 2, y + ch - 12, cell.scalar, size: 11, .quiet, .middle) }
            sheet.reach(x + cw - (isTiled || isCard ? 0 : (cw - ink.width) / 2 * 0.6), y + ch - (isTiled || isCard ? 0 : air * 0.7))
        }
        if isCard, SheetFinish.current.showsTitle {
            let y = sheet.bottom + 30
            sheet.text(pad, y, font.family, size: 20, bold: true)
            sheet.text(pad, y + 22, font.style, size: 14, .quiet)
        }
        return try sheet.document()
    }

    func refinedFamilies(_ fonts: [FontSnapshot], cells: [Cell], columns: Int, em: Double, showCodes: Bool) throws -> String {
        let pad = RefinedSheet.padding, isOne = Set(fonts.map(\.family)).count == 1
        let ink = inkRange(cells.map { ($0.glyph, em / Double($0.font.unitsPerEm)) })
        var sheet = RefinedSheet(isOne ? fonts[0].family : "Font comparison")
        sheet.notes = ["Equal em of \(RefinedSheet.number(em)) px. Independent character outlines, not shaped."]
        let names = max(RefinedSheet.widest(fonts.map { isOne ? $0.style : $0.family }, size: 13, bold: true),
                        isOne ? 0 : RefinedSheet.widest(fonts.map(\.style), size: 12)) + 28
        let codes = showCodes ? RefinedSheet.widest(cells.prefix(columns).map(\.scalar), size: 11) : 0
        let hasGaps = cells.contains { $0.glyph?.outline.isEmpty ?? true }
        let cw = max(ink.width + em * 0.36, codes + 14, hasGaps ? 80 : 0).rounded(.up), ch = (ink.up + max(ink.down, isOne ? 0 : 12) + 32).rounded(.up)
        var top = sheet.top
        if showCodes {
            for (i, cell) in cells.prefix(columns).enumerated() { sheet.text(pad + names + (Double(i) + 0.5) * cw, top + 8, cell.scalar, size: 11, .quiet, .middle) }
            top += 20
        }
        let end = pad + names + Double(columns) * cw
        for (row, font) in fonts.enumerated() {
            let y = top + Double(row) * ch, baseline = y + 16 + ink.up
            if row > 0 || showCodes { sheet.line(pad, y, end, y) }
            sheet.text(pad, baseline, isOne ? font.style : font.family, size: 13, bold: true)
            if !isOne { sheet.text(pad, baseline + 16, font.style, size: 12, .quiet) }
            for column in 0..<columns {
                place(cells[row * columns + column], x: pad + names + (Double(column) + 0.5) * cw, baseline: baseline,
                      scale: em / Double(font.unitsPerEm), middle: baseline - ink.up / 2, in: &sheet)
            }
            sheet.reach(end, y + ch - 8)
        }
        return try sheet.document()
    }

    func refinedAtlas(font: FontSnapshot, block: UnicodeBlock, range: [UInt32], page: Int, pages: Int, em: Double) throws -> String {
        let glyphs = Dictionary(font.glyphs.map { ($0.scalar, $0) }) { first, _ in first }
        let scale = em / Double(font.unitsPerEm), pad = RefinedSheet.padding
        let ink = inkRange(range.map { (glyphs[ScalarCode.canonical($0)], scale) })
        let eligible = range.filter(block.isEligible), mapped = eligible.count { glyphs[ScalarCode.canonical($0)] != nil }
        var sheet = RefinedSheet(block.name, font.fullName + (pages > 1 ? ", page \(page) of \(pages)" : ""))
        sheet.notes = ["Unicode \(UnicodeRepertoire.version). The font has \(mapped) of \(eligible.count) characters on this page. Em \(RefinedSheet.number(em)) px."]
        let size = max(ink.width + 18, ink.up + ink.down + 18, 40).rounded(.up), gap = 6.0
        let head = RefinedSheet.widest(range.enumerated().filter { $0.offset % 16 == 0 }.map { Self.rowName($0.element) }, size: 11) + 14
        let left = pad + head, top = sheet.top + 18
        var states = Set<String>()
        for column in 0..<16 { sheet.text(left + Double(column) * (size + gap) + size / 2, sheet.top + 6, String(column, radix: 16, uppercase: true), size: 11, .quiet, .middle) }
        for (i, value) in range.enumerated() {
            let code = ScalarCode.canonical(value), x = left + Double(i % 16) * (size + gap), y = top + Double(i / 16) * (size + gap)
            if i % 16 == 0 { sheet.text(pad, y + size / 2 + 4, Self.rowName(value), size: 11, .quiet) }
            let glyph = glyphs[code]
            let state = block.isNonprinting(value) ? "excluded" : !block.isEligible(value) ? "reserved"
                : glyph.map { $0.outline.isEmpty ? "empty" : "mapped" } ?? "missing"
            states.insert(state)
            sheet.raw("<g data-codepoint=\"\(code)\" data-state=\"\(state)\"><title>\(code)</title>")
            switch state {
            case "mapped":
                sheet.rect(x, y, size, size, radius: 8, .soft)
                if let glyph, let b = glyph.bounds {
                    let baseline = y + (size - ink.up - ink.down) / 2 + ink.up
                    sheet.outline(glyph.outline, x: x + size / 2 - (b.minX + b.maxX) / 2 * scale, y: baseline, scale: scale)
                }
            case "empty": sheet.rect(x, y, size, size, radius: 8, .tint)
            case "missing": sheet.rect(x, y, size, size, radius: 8, .missingTint)
            default: sheet.dot(x + size / 2, y + size / 2, radius: 1.5, fill: .rule, stroke: .rule)
            }
            sheet.raw("</g>")
            sheet.reach(x + size, y + size)
        }
        var x = left
        let y = sheet.bottom + 26
        for (state, name) in [("empty", "Space"), ("missing", "Not in the font"), ("excluded", "Control character"), ("reserved", "Not assigned")] where states.contains(state) {
            switch state {
            case "empty": sheet.rect(x, y - 10, 12, 12, radius: 3, .tint)
            case "missing": sheet.rect(x, y - 10, 12, 12, radius: 3, .missingTint)
            default: sheet.dot(x + 6, y - 4, radius: 1.5, fill: .rule, stroke: .rule)
            }
            // Both kinds of gap look the same, so one key serves both.
            let label = state == "excluded" && states.contains("reserved") ? "Control character or not assigned" : name
            if state == "reserved", states.contains("excluded") { continue }
            sheet.text(x + 18, y, label, size: 12, .quiet)
            x += 18 + InterMetrics.width(of: label, size: 12) + 24
        }
        return try sheet.document()
    }

    private static func rowName(_ value: UInt32) -> String { String(ScalarCode.canonical(value).dropLast()) + "x" }

    func refinedCoverage(fonts: [FontSnapshot], blocks: [UnicodeBlock]) throws -> String {
        let pad = RefinedSheet.padding
        var sheet = RefinedSheet("Characters in the font")
        sheet.notes = ["Unicode \(UnicodeRepertoire.version). Mapped of assigned printing characters in each block. This does not say that a language is supported."]
        let names = max(RefinedSheet.widest(blocks.map(\.name), size: 13, bold: true), 150) + 28
        let cw = max(150, RefinedSheet.widest(fonts.map(\.family), size: 13, bold: true) + 8), gap = 24.0, ch = 50.0
        func column(_ i: Int) -> Double { pad + names + Double(i) * (cw + gap) }
        for (i, font) in fonts.enumerated() {
            sheet.text(column(i), sheet.top + 6, font.family, size: 13, bold: true)
            sheet.text(column(i), sheet.top + 23, font.style, size: 12, .quiet)
        }
        let top = sheet.top + 38, end = column(fonts.count) - gap
        for (row, block) in blocks.enumerated() {
            let y = top + Double(row) * ch
            sheet.line(pad, y, end, y)
            sheet.text(pad, y + 21, block.name, size: 13)
            sheet.text(pad, y + 38, "\(ScalarCode.canonical(block.first)) to \(ScalarCode.canonical(block.last))", size: 11, .quiet)
            for (i, font) in fonts.enumerated() {
                guard font.unicodeVersion == UnicodeRepertoire.version, let proof = font.blockCoverage?.first(where: { $0.block == block.id }) else {
                    throw TypographyError.invalidSnapshot("Missing complete cmap inventory: " + font.identity.ref + " / " + block.id)
                }
                let count = proof.mapped.count, share = Double(count) / Double(block.denominator), x = column(i)
                // Neither all nor nothing comes from rounding.
                let percent = count == 0 ? "0 %" : count == block.denominator ? "100 %" : share < 0.01 ? "< 1 %" : "\(min(99, Int((share * 100).rounded()))) %"
                sheet.raw("<g data-block=\"\(block.id)\" data-font=\"\(SVG.escape(font.identity.ref))\" data-mapped=\"\(count)\" data-eligible=\"\(block.denominator)\">")
                sheet.text(x, y + 21, percent, size: 13, bold: true, count == 0 ? .quiet : .ink)
                sheet.text(x + cw, y + 21, "\(count) of \(block.denominator)", size: 11, .quiet, .end)
                sheet.rect(x, y + 31, cw, 5, radius: 2.5, .track)
                if count > 0 { sheet.rect(x, y + 31, max(5, cw * share), 5, radius: 2.5, .accent) }
                sheet.raw("</g>")
            }
        }
        return try sheet.document()
    }

    private static let emojiGroups = [
        "smileys-emotion": "Smileys & emotion", "people-body": "People & body", "animals-nature": "Animals & nature",
        "food-drink": "Food & drink", "travel-places": "Travel & places",
    ]

    func refinedEmoji(_ font: FontSnapshot, _ page: EmojiEvidence, _ em: Double, _ columns: Int, _ codes: Bool) throws -> String {
        let pad = RefinedSheet.padding, pages = (page.total + page.pageSize - 1) / page.pageSize
        var sheet = RefinedSheet(Self.emojiGroups[page.group] ?? page.group.replacingOccurrences(of: "-", with: " ").capitalizedFirst, "OpenMoji" + (pages > 1 ? ", page \(page.page) of \(pages)" : ""))
        sheet.notes = ["Emoji \(page.version), \(page.total) sequences in this group, drawn from the color layers of the font."]
        let gap = 10.0, cw = max(em + 40, 104).rounded(.up)
        let labels = page.entries.map { e in
            RefinedSheet.wrapped(e.label.capitalizedFirst, width: cw, size: 12)
                + (codes ? RefinedSheet.wrapped(e.sequence.joined(separator: " "), width: cw, size: 10) : [])
        }
        let words = page.entries.map { RefinedSheet.wrapped($0.label.capitalizedFirst, width: cw, size: 12).count }
        var y = sheet.top
        for start in stride(from: 0, to: page.entries.count, by: columns) {
            let row = start..<min(start + columns, page.entries.count)
            for i in row {
                let entry = page.entries[i], x = pad + Double(i - start) * (cw + gap), tile = em + 28
                sheet.raw("<g><title>\(SVG.escape(entry.label + " — " + entry.sequence.joined(separator: " ")))</title>")
                // Color glyphs have dark contours, made for a light page.
                if SpecimenColors.current.isDark, !entry.layers.isEmpty { sheet.raw(SVG.plate(x, y, cw, tile, radius: 12)) } else {
                    sheet.rect(x, y, cw, tile, radius: 12, .soft)
                }
                sheet.reach(x + cw, y + tile)
                if entry.layers.isEmpty {
                    sheet.text(x + cw / 2, y + tile / 2 + 4, "Missing", size: 11, .missing, .middle)
                } else {
                    let minX = entry.layers.map(\.bounds.minX).min()!, maxX = entry.layers.map(\.bounds.maxX).max()!
                    let minY = entry.layers.map(\.bounds.minY).min()!, maxY = entry.layers.map(\.bounds.maxY).max()!
                    let scale = min(em / Double(font.unitsPerEm), em / max(1, max(maxX - minX, maxY - minY)))
                    for layer in entry.layers {
                        let color = "#" + layer.rgba.prefix(3).map { String(format: "%02x", $0) }.joined()
                        sheet.raw(SVG.path(layer.outline, x: x + cw / 2 - (minX + maxX) * scale / 2, y: y + tile / 2 + (minY + maxY) * scale / 2,
                                           scale: scale, fill: color, opacity: Double(layer.rgba[3]) / 255))
                    }
                }
                for (j, line) in labels[i].enumerated() {
                    sheet.text(x + cw / 2, y + tile + 17 + Double(j) * 15, line, size: j < words[i] ? 12 : 10, j < words[i] ? .ink : .quiet, .middle)
                }
                sheet.raw("</g>")
            }
            y += em + 28 + 15 * Double(row.map { labels[$0].count }.max() ?? 1) + 22
        }
        // The licence asks for the name of the source, so it is not one of the notes that can be hidden.
        let width = sheet.right - pad
        for line in RefinedSheet.wrapped("OpenMoji by HfG Schwäbisch Gmünd and contributors, CC BY-SA 4.0, openmoji.org", width: width, size: 11) {
            sheet.text(pad, sheet.bottom + 26, line, size: 11, .quiet)
        }
        return try sheet.document()
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: Shaped text

extension TypographyRenderer {
    static func axisName(_ tag: String) -> String {
        ["wght": "Weight", "wdth": "Width", "slnt": "Slant", "ital": "Italic", "opsz": "Optical size", "GRAD": "Grade"][tag] ?? tag
    }

    private static func describe(_ coordinates: [AxisCoordinate]) -> String {
        coordinates.map { axisName($0.tag) + " " + RefinedSheet.number($0.value) }.joined(separator: ", ")
    }

    func refinedRows(_ rows: [ShapedRow], profile: SpecimenProfile, group: String?) throws -> String {
        let pad = RefinedSheet.padding, fonts = rows.map(\.font), one = fonts[0]
        let isOneFamily = Set(fonts.map(\.family)).count == 1
        var title = one.fullName, subtitle: String?
        var labels: [(name: String, detail: String?)] = []
        var isNumber = false
        switch profile {
        case .pangram, .fontCard: break
        case .waterfall:
            isNumber = true
            labels = rows.map { (RefinedSheet.number($0.em), nil) }
        case .typeScale:
            title = "Type scale"
            let isOneFace = isOneFamily && Set(fonts.map(\.style)).count == 1
            subtitle = isOneFace ? one.fullName : isOneFamily ? one.family : nil
            labels = rows.map { row in
                let face = isOneFace ? "" : (isOneFamily ? row.font.style : row.font.fullName) + ", "
                return (row.role, face + RefinedSheet.number(row.em) + (row.lineHeight.map { "/" + RefinedSheet.number($0) } ?? ""))
            }
        case .axisStrip:
            title = one.family
            let first = rows[0].coordinates
            let varying = first.filter { c in rows.contains { $0.coordinates.first { $0.tag == c.tag }?.value != c.value } }.map(\.tag)
            subtitle = Self.describe(first.filter { !varying.contains($0.tag) })
            labels = rows.map { row in (Self.describe(row.coordinates.filter { varying.contains($0.tag) }), nil) }
        case .namedInstances:
            title = one.family
            labels = rows.map { ($0.role, Self.describe($0.coordinates)) }
        default:
            title = profile == .superfamily ? group ?? one.family : isOneFamily ? one.family : "Font comparison"
            labels = fonts.map { isOneFamily ? ($0.style, nil) : ($0.family, $0.style) }
        }
        var sheet = RefinedSheet(title, subtitle)
        sheet.notes = ["Shaped outlines of the exact font." + (Set(rows.map(\.em)).count == 1 ? " Em \(RefinedSheet.number(one.unitsPerEm == 0 ? 0 : rows[0].em)) px." : " Sizes in px.")]
        let names = max(RefinedSheet.widest(labels.map(\.name), size: 13, bold: !isNumber), RefinedSheet.widest(labels.compactMap(\.detail), size: 12))
        let extents = rows.map { $0.extent() }
        let start = labels.isEmpty ? pad : pad + names + 28, left = extents.map(\.left).min() ?? 0
        let end = start + (extents.map(\.right).max() ?? 0) - left
        var y = sheet.top
        for (i, (row, extent)) in zip(rows, extents).enumerated() {
            // Below the heading the room is measured from the ink, not from the ascender.
            let ink = row.run.glyphs.compactMap { g in g.bounds.map { ($0.maxY + g.yOffset) * row.em / Double(row.font.unitsPerEm) } }.max() ?? 0
            let above = i == 0 ? max(ink, 13) + 4 : max(extent.top, 13) + 6
            let below = max(-extent.bottom, labels.isEmpty || labels[i].detail == nil ? 6 : 24) + 8
            let baseline = y + above
            if i > 0 { sheet.line(pad, y, end, y) }
            if !labels.isEmpty {
                if isNumber { sheet.text(pad + names, baseline, labels[i].name, size: 13, .quiet, .end) } else {
                    sheet.text(pad, baseline, labels[i].name, size: 13, bold: true)
                }
                if let detail = labels[i].detail { sheet.text(pad, baseline + 17, detail, size: 12, .quiet) }
            }
            sheet.run(row.run, x: start - left, y: baseline, scale: row.em / Double(row.font.unitsPerEm))
            y = baseline + below
            sheet.reach(end, y - 8)
        }
        return try sheet.document()
    }

    func refinedAxisMatrix(_ rows: [ShapedRow], columns: Int, x: AxisSampling, y: AxisSampling) throws -> String {
        let pad = RefinedSheet.padding, font = rows[0].font, scale = rows[0].em / Double(font.unitsPerEm)
        let fixed = rows[0].coordinates.filter { $0.tag != x.tag && $0.tag != y.tag }
        var sheet = RefinedSheet(font.family, Self.describe(fixed))
        sheet.notes = ["Outlines of the variable font at these coordinates. Em \(RefinedSheet.number(rows[0].em)) px."]
        let heads = x.values.map { Self.axisName(x.tag) + " " + RefinedSheet.number($0) }, sides = y.values.map { Self.axisName(y.tag) + " " + RefinedSheet.number($0) }
        let extents = rows.map { $0.extent() }, left = extents.map(\.left).min() ?? 0
        let widths = (0..<columns).map { c in
            max(RefinedSheet.widest([heads[c]], size: 13, bold: true), stride(from: c, to: rows.count, by: columns).map { extents[$0].right - left }.max() ?? 0) + 36
        }
        let names = RefinedSheet.widest(sides, size: 13, bold: true) + 28
        let up = extents.map(\.top).max() ?? 0, down = -(extents.map(\.bottom).min() ?? 0), ch = up + down + 16
        let xs = widths.indices.map { pad + names + widths[..<$0].reduce(0, +) }, end = pad + names + widths.reduce(0, +) - 36
        for (i, head) in heads.enumerated() { sheet.text(xs[i], sheet.top + 6, head, size: 13, bold: true) }
        for (i, row) in rows.enumerated() {
            let top = sheet.top + 20 + Double(i / columns) * ch, baseline = top + 8 + up
            if i % columns == 0 {
                sheet.line(pad, top, end, top)
                sheet.text(pad, baseline, sides[i / columns], size: 13, bold: true)
            }
            sheet.run(row.run, x: xs[i % columns] - left, y: baseline, scale: scale)
            sheet.reach(end, baseline + down)
        }
        return try sheet.document()
    }

    /// One row per setting, one column per sample, so that the settings stand under each other.
    func refinedFeatures(font: FontSnapshot, profile: SpecimenProfile, inventory: LayoutFeatureInventory, trials: [FeatureTrial], groups: [[ShapedRun]], em: Double) throws -> String {
        let pad = RefinedSheet.padding, scale = em / Double(font.unitsPerEm)
        let title = switch profile {
        case .kerningPairs: "Kerning"
        case .ligatures: "Ligatures"
        case .numeralStyles: "Numerals"
        case .diacritics: "Accents"
        default: "OpenType features"
        }
        var sheet = RefinedSheet(title, font.fullName)
        let tags = Set(trials.flatMap(\.features).map(\.tag)).sorted()
        sheet.notes = ["Differences are measured against the first row, in units of 1/\(font.unitsPerEm) em."]
            + (tags.isEmpty ? [] : ["Where the font lists the features: " + tags.map { $0 + " " + inventory.sources($0) }.joined(separator: ", ") + "."])
        func settings(_ t: FeatureTrial) -> String { t.features.map { $0.tag + ($0.value == 0 ? " off" : $0.value == 1 ? " on" : " \($0.value)") }.joined(separator: ", ") }
        func advance(_ run: ShapedRun) -> Double { run.glyphs.reduce(0) { $0 + $1.xAdvance } }
        func effect(_ a: ShapedRun, _ b: ShapedRun) -> (id: String, text: String, changed: Bool) {
            let delta = advance(b) - advance(a)
            let shift = delta == 0 ? "" : RefinedSheet.number(abs(delta)) + (delta < 0 ? " narrower" : " wider")
            if a.glyphs.map(\.glyphID) != b.glyphs.map(\.glyphID) || a.glyphs.map(\.cluster) != b.glyphs.map(\.cluster) {
                return ("Glyph sequence changed", "Other glyphs" + (shift.isEmpty ? "" : ", " + shift), true)
            }
            guard zip(a.glyphs, b.glyphs).contains(where: { $0.xAdvance != $1.xAdvance || $0.xOffset != $1.xOffset || $0.yOffset != $1.yOffset }) else {
                return ("No observed difference", "No difference", false)
            }
            return ("Position changed", shift.isEmpty ? "Moved" : shift.capitalizedFirst, true)
        }
        let extents = groups.map { $0.map { ShapedRow(font: font, run: $0, em: em, label: "", lineHeight: nil).extent() } }
        // The labels of the fixed trials say what is switched; the tags are for the notes.
        let details = trials.map { profile == .featureProof ? RefinedSheet.wrapped(settings($0), width: 170, size: 12) : [""] }
        if profile != .featureProof { sheet.notes += trials.map { $0.label + ": " + settings($0) + "." } }
        let names = max(RefinedSheet.widest(trials.map(\.label), size: 13, bold: true), RefinedSheet.widest(details.flatMap { $0 }, size: 12)) + 32
        let lefts = extents.map { $0.map(\.left).min() ?? 0 }
        let widths = groups.indices.map { g in
            max((extents[g].map(\.right).max() ?? 0) - lefts[g], RefinedSheet.widest(groups[g].map { effect(groups[g][0], $0).text }, size: 12)) + 40
        }
        let xs = widths.indices.map { pad + names + widths[..<$0].reduce(0, +) }, end = pad + names + widths.reduce(0, +) - 40
        var y = sheet.top
        for (t, trial) in trials.enumerated() {
            let inks = groups.map { $0[t] }.flatMap(\.glyphs)
            let up = max(inks.compactMap { g in g.bounds.map { ($0.maxY + g.yOffset) * scale } }.max() ?? 0, 13)
            let down = max(inks.compactMap { g in g.bounds.map { -($0.minY + g.yOffset) * scale } }.max() ?? 0, 0)
            let baseline = y + 16 + up, noteY = baseline + down + 24
            if t > 0 { sheet.line(pad, y, end, y) }
            sheet.text(pad, baseline, trial.label, size: 13, bold: true)
            for (j, line) in details[t].enumerated() where !line.isEmpty { sheet.text(pad, baseline + 17 + Double(j) * 15, line, size: 12, .quiet) }
            for (g, group) in groups.enumerated() {
                let run = group[t], change = effect(group[0], run)
                let tags = (run.key.features ?? []).map { "\($0.tag)=\($0.value)" }.joined(separator: ",")
                sheet.raw("<g data-sample=\"\(SVG.escape(run.key.text))\" data-sample-index=\"\(g)\" data-trial=\"\(t)\" data-settings=\"\(SVG.escape(tags))\" data-advance=\"\(SVG.n(advance(run)))\" data-glyph-ids=\"\(run.glyphs.map { String($0.glyphID) }.joined(separator: ","))\" data-effect=\"\(t == 0 ? "Reference" : change.id)\">")
                sheet.run(run, x: xs[g] - lefts[g], y: baseline, scale: scale)
                if t > 0 { sheet.text(xs[g], noteY, change.text, size: 12, change.changed ? .accent : .quiet) }
                sheet.raw("</g>")
            }
            y = max(t > 0 ? noteY + 14 : baseline + down + 18, baseline + 17 + Double(details[t].count - 1) * 15 + 16)
            sheet.reach(end, y - 14)
        }
        return try sheet.document()
    }
}

// MARK: Geometry

extension TypographyRenderer {
    /// Facts in a row, name above value.
    private func facts(_ items: [(String, String)], x: Double, y: Double, in sheet: inout RefinedSheet) {
        var x = x
        for (name, value) in items {
            sheet.text(x, y, name, size: 12, .quiet)
            sheet.text(x, y + 20, value, size: 15, bold: true)
            x += max(InterMetrics.width(of: name, size: 12), InterMetrics.width(of: value, size: 15, bold: true)) + 28
        }
    }

    /// A measure: a line with its ends marked and its value below.
    private func measure(_ x1: Double, _ x2: Double, y: Double, _ label: String, in sheet: inout RefinedSheet) {
        sheet.line(x1, y, x2, y, .accent)
        for x in [x1, x2] { sheet.line(x, y - 4, x, y + 4, .accent) }
        sheet.text((x1 + x2) / 2, y + 19, label, size: 12, bold: true, .accent, .middle)
    }

    func refinedAnatomy(font: FontSnapshot, glyph: SnapshotGlyph, bounds: FontBounds, em: Double, showCode: Bool) throws -> String {
        let s = em / Double(font.unitsPerEm), pad = RefinedSheet.padding
        var sheet = RefinedSheet(font.fullName, showCode ? glyph.scalar : nil)
        sheet.notes = ["Measures in font units, \(font.unitsPerEm) to the em. Glyph \(glyph.glyphID). The tinted area is the ink."]
        var guides: [(String, Double)] = [("Ascender", font.ascender), ("Baseline", 0), ("Descender", font.descender)]
        if let cap = font.capHeight { guides.append(("Cap height", cap)) }
        if let x = font.xHeight { guides.append(("x-height", x)) }
        guides.sort { $0.1 > $1.1 }
        let hi = max(bounds.maxY, guides[0].1), lo = min(bounds.minY, guides[guides.count - 1].1)
        let ox = pad + 24 - min(0, bounds.minX) * s, baseline = sheet.top + 6 + hi * s
        let right = ox + max(glyph.advance, bounds.maxX) * s + 24
        sheet.rect(ox + bounds.minX * s, baseline - bounds.maxY * s, (bounds.maxX - bounds.minX) * s, (bounds.maxY - bounds.minY) * s, .tint)
        var labelY = -Double.infinity
        let values = right + 16 + RefinedSheet.widest(guides.map(\.0), size: 12) + 14 + RefinedSheet.widest(guides.map { RefinedSheet.number($0.1) }, size: 12, bold: true)
        for (name, value) in guides {
            let y = baseline - value * s
            labelY = max(y + 4, labelY + 17)
            sheet.line(pad, y, right, y, value == 0 ? .accent : .guide)
            if labelY > y + 4.5 { sheet.line(right, y, right + 11, labelY - 4, .guide) } else { sheet.line(right, y, right + 11, y, value == 0 ? .accent : .guide) }
            sheet.text(right + 16, labelY, name, size: 12, .quiet)
            sheet.text(values, labelY, RefinedSheet.number(value), size: 12, bold: true, .ink, .end)
        }
        sheet.outline(glyph.outline, x: ox, y: baseline, scale: s)
        let bottom = max(baseline - lo * s, labelY) + 22
        measure(ox, ox + glyph.advance * s, y: bottom, "Advance " + RefinedSheet.number(glyph.advance), in: &sheet)
        facts([("Ink width", RefinedSheet.number(bounds.maxX - bounds.minX)), ("Ink height", RefinedSheet.number(bounds.maxY - bounds.minY)),
               ("Left space", RefinedSheet.number(bounds.minX)), ("Right space", RefinedSheet.number(glyph.advance - bounds.maxX))],
              x: pad, y: bottom + 52, in: &sheet)
        return try sheet.document()
    }

    func refinedOutline(font: FontSnapshot, glyph: SnapshotGlyph, bounds: FontBounds, em: Double, showHandles: Bool) throws -> String {
        let s = em / Double(font.unitsPerEm), pad = RefinedSheet.padding
        let points = glyph.outline.flatMap(\.points), xs = points.map(\.x) + [bounds.minX], ys = points.map(\.y) + [bounds.maxY]
        var sheet = RefinedSheet(font.fullName, glyph.scalar)
        let ox = pad + 8 - xs.min()! * s, baseline = sheet.top + 8 + ys.max()! * s
        func at(_ p: FontPoint) -> (x: Double, y: Double) { (ox + p.x * s, baseline - p.y * s) }
        sheet.outline(glyph.outline, x: ox, y: baseline, scale: s, .tint)
        var ends: [FontPoint] = [], controls: [FontPoint] = [], contours = 0
        var previous: FontPoint?
        func handle(_ a: FontPoint, _ b: FontPoint, _ sheet: inout RefinedSheet) {
            let a = at(a), b = at(b)
            sheet.line(a.x, a.y, b.x, b.y, .second)
        }
        for command in glyph.outline {
            guard let end = command.points.last else { previous = nil; continue }
            if command.kind == .move { contours += 1 }
            let inner = command.points.dropLast()
            controls += inner
            if showHandles, let first = inner.first, let last = inner.last, let previous {
                // Each handle belongs to the end it pulls at; there is no line between two handles.
                handle(previous, first, &sheet); handle(last, end, &sheet)
            }
            // A contour may return to its first point, which is one point for the reader.
            if !ends.contains(end) || command.kind == .move { ends.append(end) }
            previous = end
        }
        let size = 3.5
        if showHandles { for p in controls { let q = at(p); sheet.dot(q.x, q.y, radius: 3, fill: .page, stroke: .second) } }
        for p in ends { let q = at(p); sheet.dot(q.x, q.y, radius: size, fill: .accent, stroke: .page) }
        sheet.reach(ox + xs.max()! * s + 8, baseline - ys.min()! * s + 8)
        let y = sheet.bottom + 30
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)" + (n == 1 ? "" : "s") }
        sheet.dot(pad + 5, y - 4, radius: size, fill: .accent, stroke: .page)
        sheet.text(pad + 16, y, count(ends.count, "point"), size: 12)
        var x = pad + 16 + InterMetrics.width(of: count(ends.count, "point"), size: 12) + 24
        if showHandles, !controls.isEmpty {
            sheet.dot(x + 4, y - 4, radius: 3, fill: .page, stroke: .second)
            sheet.text(x + 15, y, count(controls.count, "handle"), size: 12)
            x += 15 + InterMetrics.width(of: count(controls.count, "handle"), size: 12) + 24
        }
        sheet.text(x, y, count(contours, "contour"), size: 12, .quiet)
        sheet.notes = ["Glyph \(glyph.glyphID), \(font.unitsPerEm) units to the em. Implied points of TrueType outlines may be reconstructed."]
        return try sheet.document()
    }

    func refinedProportions(_ entries: [(font: FontSnapshot, glyph: SnapshotGlyph, bounds: FontBounds, scale: Double)], scalar: String, target: Double, normalization: ProportionNormalization) throws -> String {
        let pad = RefinedSheet.padding, isOne = Set(entries.map(\.font.family)).count == 1
        let basis = switch normalization {
        case .equalEm: "same size"
        case .inkHeight: "same ink height"
        case .capHeight: "same cap height"
        case .xHeight: "same x-height"
        }
        var sheet = RefinedSheet(isOne ? entries[0].font.family : "Font comparison", scalar + ", " + basis)
        sheet.notes = ["Target \(RefinedSheet.number(target)) px. Effective em: " + entries.map { RefinedSheet.number(Double($0.font.unitsPerEm) * $0.scale) }.joined(separator: ", ") + " px. Tinted areas are the ink. Sizes in px."]
        let up = entries.map { $0.bounds.maxY * $0.scale }.max() ?? 0, down = max(0, -(entries.map { $0.bounds.minY * $0.scale }.min() ?? 0))
        let texts = entries.map { e -> (String, String, String, String) in
            (isOne ? e.font.style : e.font.family, isOne ? "" : e.font.style,
             "Ink " + RefinedSheet.number((e.bounds.maxX - e.bounds.minX) * e.scale) + " × " + RefinedSheet.number((e.bounds.maxY - e.bounds.minY) * e.scale),
             "Advance " + RefinedSheet.number(e.glyph.advance * e.scale))
        }
        let widths = zip(entries, texts).map { e, t in
            max((e.bounds.maxX - e.bounds.minX) * e.scale, RefinedSheet.widest([t.0], size: 13, bold: true), RefinedSheet.widest([t.1, t.2, t.3], size: 12))
        }
        let baseline = sheet.top + up, end = pad + widths.reduce(0, +) + 32 * Double(entries.count - 1)
        var x = pad
        for ((e, t), w) in zip(zip(entries, texts), widths) {
            let b = e.bounds, s = e.scale
            sheet.rect(x, baseline - b.maxY * s, (b.maxX - b.minX) * s, (b.maxY - b.minY) * s, .tint)
            sheet.outline(e.glyph.outline, x: x - b.minX * s, y: baseline, scale: s)
            var y = baseline + down + 28
            sheet.text(x, y, t.0, size: 13, bold: true)
            for line in [t.1, t.2, t.3] where !line.isEmpty { y += 17; sheet.text(x, y, line, size: 12, .quiet) }
            x += w + 32
        }
        sheet.line(pad, baseline, end, baseline, .guide)
        return try sheet.document()
    }

    func refinedSpacing(font: FontSnapshot, glyphs: [SnapshotGlyph], em: Double) throws -> String {
        let s = em / Double(font.unitsPerEm), pad = RefinedSheet.padding
        var sheet = RefinedSheet(font.fullName)
        sheet.notes = ["Measures in font units, \(font.unitsPerEm) to the em. The grey area is the advance width, blue strips are the space beside the ink, orange strips are ink that reaches beyond it."]
        let up = max(font.ascender * s, glyphs.compactMap { $0.bounds?.maxY }.max().map { $0 * s } ?? 0)
        let down = max(-font.descender * s, -(glyphs.compactMap { $0.bounds?.minY }.min().map { $0 * s } ?? 0))
        let baseline = sheet.top + up
        var x = pad
        for glyph in glyphs {
            let lines = glyph.bounds.map { ["Left " + RefinedSheet.number($0.minX), "Right " + RefinedSheet.number(glyph.advance - $0.maxX)] } ?? ["No ink"]
            let over = glyph.bounds.map { (max(0, -$0.minX * s), max(0, ($0.maxX - glyph.advance) * s)) } ?? (0, 0)
            let label = RefinedSheet.number(glyph.advance)
            let w = max(over.0 + glyph.advance * s + over.1, RefinedSheet.widest(lines, size: 12), InterMetrics.width(of: label, size: 12, bold: true))
            let ox = x + (w - over.0 - glyph.advance * s - over.1) / 2 + over.0, end = ox + glyph.advance * s
            sheet.raw("<g data-codepoint=\"\(glyph.scalar)\" data-advance=\"\(SVG.n(glyph.advance))\"><title>\(glyph.scalar)</title>")
            sheet.rect(ox, baseline - up, glyph.advance * s, up + down, .soft)
            if let b = glyph.bounds {
                let l = ox + b.minX * s, r = ox + b.maxX * s
                sheet.rect(min(ox, l), baseline - up, abs(l - ox), up + down, l >= ox ? .tint : .missingTint)
                sheet.rect(min(end, r), baseline - up, abs(end - r), up + down, r <= end ? .tint : .missingTint)
            }
            sheet.line(ox, baseline, end, baseline, .guide)
            sheet.outline(glyph.outline, x: ox, y: baseline, scale: s)
            let y = baseline + down + 14
            if glyph.advance > 0 { measure(ox, end, y: y, label, in: &sheet) }
            for (i, line) in lines.enumerated() { sheet.text(ox + glyph.advance * s / 2, y + 38 + Double(i) * 16, line, size: 12, .quiet, .middle) }
            sheet.raw("</g>")
            sheet.reach(x + w, y)
            x += w + 24
        }
        return try sheet.document()
    }
}

extension UnicodeBlock {
    /// How many pages of `rows` rows of 16 characters the block has.
    func pageCount(rows: Int) -> Int { (Int(last - first) + rows * 16) / (rows * 16) }
}
