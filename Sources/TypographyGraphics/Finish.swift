import Foundation

/// How a specimen is finished. The outlines and measures it shows are the same.
public enum SpecimenFinish: String, Hashable, Sendable, CaseIterable {
    /// Framed cells and every technical line.
    case plain
    /// Labels in Inter, soft areas instead of frames, rounded numbers. The sheet is only as large as its content. The default.
    case refined
}

/// What a specimen is drawn with besides its request and colors.
struct SheetFinish: Sendable {
    var finish = SpecimenFinish.refined
    var showsTitle = true
    var showsNotes = false

    static var isRefined: Bool { current.finish == .refined }
    @TaskLocal static var current = SheetFinish()
}

extension SpecimenColors {
    /// The neutral light sheet of the refined finish.
    public static let refined = SpecimenColors(table: [
        "#fffcf6": "#ffffff", "#192e3d": "#1d1d1f", "#526473": "#6e6e73",
        "#ffffff": "#f5f5f7", "#f8faf9": "#f5f5f7", "#f5f4ed": "#f5f5f7", "#f2f4f2": "#f5f5f7", "#f0f5f1": "#f5f5f7",
        "#d8dfdf": "#e3e3e8", "#c5d2d1": "#d2d2d7", "#a2b1b8": "#a1a1a6", "#e5ded2": "#e9e9ed",
        "#087b78": "#0066cc", "#6c9e9a": "#a9c9ee", "#c27c3e": "#e8730c", "#b86f39": "#e8730c", "#8e482d": "#b25000",
        "#e9f1f4": "#dfecfa", "#fae8db": "#fdeee1", "#eeecea": "#ececf0",
    ], isDark: false)

    /// The neutral dark sheet of the refined finish.
    public static let refinedDark = SpecimenColors(table: [
        "#fffcf6": "#1c1c1e", "#192e3d": "#f5f5f7", "#526473": "#a1a1a6",
        "#ffffff": "#2c2c2e", "#f8faf9": "#2c2c2e", "#f5f4ed": "#2c2c2e", "#f2f4f2": "#2c2c2e", "#f0f5f1": "#2c2c2e",
        "#d8dfdf": "#3a3a3c", "#c5d2d1": "#48484a", "#a2b1b8": "#76767b", "#e5ded2": "#3a3a3c",
        "#087b78": "#4da3ff", "#6c9e9a": "#46688f", "#c27c3e": "#ff9f0a", "#b86f39": "#ff9f0a", "#8e482d": "#ffb340",
        "#e9f1f4": "#243b55", "#fae8db": "#40301d", "#eeecea": "#343437",
    ], isDark: true)
}

/// Text measurement with the advance widths of Inter, the font of the labels in the refined finish.
public enum InterMetrics {
    /// The CSS font stack written into SVG.
    public static let fontFamily = "Inter, system-ui, -apple-system, Helvetica, Arial, sans-serif"

    public static func width(of text: String, size: Double, bold: Bool = false) -> Double {
        let table = bold ? semiboldWidths : regularWidths
        var units = 0
        for scalar in text.unicodeScalars {
            if let w = table[scalar.value] { units += Int(w); continue }
            switch scalar.value {
            case 0x0300...0x036F, 0x200B...0x200D, 0xFE00...0xFE0F: continue
            case 0x3000...0x9FFF, 0xAC00...0xD7AF, 0xFF00...0xFFEF, 0x1F000...0x1FAFF: units += 1000
            default: units += 640
            }
        }
        return Double(units) / 1000 * size
    }
}
