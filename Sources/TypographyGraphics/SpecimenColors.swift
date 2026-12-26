import Foundation

/// The colors of a specimen: page, cards, letters, notes, guides and measures.
///
/// Letters are drawn in the text color, since a specimen shows their shape. The colors of a color font are
/// its own and never change.
public struct SpecimenColors: Hashable, Sendable {
    /// What each color of the light sheet becomes; empty for the light sheet itself.
    private var table: [String: String] = [:]
    /// Whether the page is dark, so that color glyphs, which are made for light pages, need a light plate.
    private(set) var isDark = false

    /// The warm light sheet.
    public static let light = SpecimenColors()

    private init() {}

    init(table: [String: String], isDark: Bool) { (self.table, self.isDark) = (table, isDark) }

    /// Colors of a document, each `#RRGGBB`. What is nil suits the others.
    ///
    /// - Parameters:
    ///   - background: the page. Cards are mixed from it.
    ///   - ink: letters, headings and labels. Notes are the same color, quieter.
    ///   - line: frames and baselines.
    ///   - accent: measures, their numbers and bars.
    ///   - second: ink bounds and control points. Nil keeps the orange of the light sheet, which always marks
    ///     what is missing.
    ///   - finish: whose neutral colors stand in for the ones that are nil.
    public init(background: String? = nil, ink: String? = nil, line: String? = nil, accent: String? = nil, second: String? = nil,
                finish: SpecimenFinish = .refined) {
        guard background != nil || ink != nil || line != nil || accent != nil || second != nil else {
            self = finish == .refined ? .refined : .light
            return
        }
        let base = finish == .refined ? SpecimenColors.refined : .light
        let lightPage = RGB(base.paint("#fffcf6")), darkInk = RGB(base.paint("#192e3d")), white = RGB("#ffffff")
        let given = ink.map(RGB.init)
        let page = background.map(RGB.init) ?? (given.map { $0.luminance > 0.4 ? darkInk : lightPage } ?? lightPage)
        let text = given ?? (darkInk.contrast(page) >= white.contrast(page) ? darkInk : white)
        let card = page.mixed(text, 0.04), track = page.mixed(text, 0.12)
        /// `color` moved towards the text until it reaches `ratio` on page and cards.
        func visible(_ color: RGB, _ ratio: Double) -> RGB {
            stride(from: 0.0, to: 1, by: 0.05).lazy.map { color.mixed(text, $0) }
                .first { $0.contrast(page) >= ratio && $0.contrast(card) >= ratio } ?? text
        }
        let quiet = stride(from: 0.4, to: 0, by: -0.04).lazy.map { text.mixed(page, $0) }
            .first { $0.contrast(page) >= 4.5 && $0.contrast(card) >= 4.5 } ?? text
        let frame = line.map(RGB.init) ?? page.mixed(text, 0.15), rule = line.map(RGB.init) ?? page.mixed(text, 0.22)
        let measure = RGB(accent ?? base.paint("#087b78")), orange = RGB(base.paint("#c27c3e")), other = second.map(RGB.init) ?? orange
        isDark = page.luminance < 0.18
        table = [
            "#fffcf6": page, "#192e3d": text, "#526473": quiet,
            "#ffffff": card, "#f8faf9": card, "#f5f4ed": card, "#f2f4f2": card, "#f0f5f1": card,
            "#d8dfdf": frame, "#c5d2d1": rule, "#a2b1b8": page.mixed(text, 0.35), "#e5ded2": track,
            "#087b78": visible(measure, 4.5), "#6c9e9a": visible(measure, 3).mixed(page, 0.25),
            "#c27c3e": visible(other, 3), "#b86f39": visible(other, 3), "#8e482d": visible(orange, 4.5),
            // The states of a character table: without outline, missing, not eligible.
            "#e9f1f4": page.mixed(measure, 0.1), "#fae8db": page.mixed(orange, 0.2), "#eeecea": page.mixed(text, 0.09),
        ].mapValues(\.hex)
    }

    func paint(_ color: String) -> String {
        table.isEmpty ? color : table[color.lowercased()] ?? color
    }

    /// The colors of the specimen that this task draws.
    @TaskLocal static var current = SpecimenColors.light

    private struct RGB {
        var r, g, b: Double

        init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }

        init(_ hex: String) {
            let v = UInt32(hex.drop { $0 == "#" }.prefix(6), radix: 16) ?? 0
            self.init(Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
        }

        var hex: String {
            func byte(_ v: Double) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
            return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
        }

        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func contrast(_ other: RGB) -> Double {
            (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
        }

        func mixed(_ other: RGB, _ share: Double) -> RGB {
            RGB(r + (other.r - r) * share, g + (other.g - g) * share, b + (other.b - b) * share)
        }
    }
}
