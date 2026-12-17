import Foundation

public struct AxisCoordinate: Codable, Equatable, Sendable {
    public let tag: String
    public let value: Double
    public init(tag: String, value: Double) { self.tag = tag; self.value = value }
}
public struct AxisSampling: Codable, Sendable {
    public let tag: String
    public let values: [Double]
    public init(tag: String, values: [Double]) { self.tag = tag; self.values = values }
}
public struct FontAxis: Codable, Sendable {
    public let tag: String
    public let name: String
    public let minimum: Double
    public let defaultValue: Double
    public let maximum: Double
}
public struct FontInstance: Codable, Sendable {
    public let index: Int
    public let name: String
    public let coordinates: [AxisCoordinate]
}
public struct VariableRun: Codable, Sendable {
    public let coordinates: [AxisCoordinate]
    public let run: ShapedRun
}
public struct VariationEvidence: Codable, Sendable {
    public let axes: [FontAxis]
    public let instances: [FontInstance]
    public let runs: [VariableRun]

    func check(_ coordinates: [AxisCoordinate]) throws {
        guard coordinates.map(\.tag) == axes.map(\.tag) else {
            throw TypographyError.invalidSnapshot("Complete sorted axis coordinates required.")
        }
        for (c,a) in zip(coordinates,axes) {
            guard c.value.isFinite, (a.minimum...a.maximum).contains(c.value),
                  Double(Float(c.value)) == c.value else {
                throw TypographyError.invalidSnapshot("Coordinate is outside axis bounds or not binary32-exact.")
            }
        }
    }
    func validate() throws {
        guard (1...16).contains(axes.count), axes.map(\.tag) == Array(Set(axes.map(\.tag))).sorted(),
              axes.allSatisfy({ a in
                  a.tag.utf8.count == 4 && a.tag.utf8.allSatisfy { (32...126).contains($0) } &&
                  !a.name.isEmpty && a.name.utf8.count <= 256 &&
                  [a.minimum,a.defaultValue,a.maximum].allSatisfy { $0.isFinite && abs($0) <= 100_000 && Double(Float($0)) == $0 } &&
                  a.minimum <= a.defaultValue && a.defaultValue <= a.maximum
              }), instances.count <= 256, (1...32).contains(runs.count),
              instances.map(\.index) == Array(0..<instances.count) else {
            throw TypographyError.invalidSnapshot("Invalid fvar inventory.")
        }
        for instance in instances {
            guard !instance.name.isEmpty, instance.name.utf8.count <= 256 else { throw TypographyError.invalidSnapshot("Invalid instance name.") }
            try check(instance.coordinates)
        }
        var total = 0
        for (i,r) in runs.enumerated() {
            try check(r.coordinates)
            try r.run.validate()
            guard !runs.prefix(i).contains(where: { $0.coordinates == r.coordinates && $0.run.key.matches(r.run.key) }) else {
                throw TypographyError.invalidSnapshot("Duplicate variable run.")
            }
            total += r.run.glyphs.reduce(0) { $0 + $1.outline.count }
            guard total <= 100_000 else { throw TypographyError.resourceLimit("Variable outlines") }
        }
    }
    func coordinates(_ selected: [AxisCoordinate]) throws -> [AxisCoordinate] {
        guard Set(selected.map(\.tag)).count == selected.count,
              Set(selected.map(\.tag)).isSubset(of: Set(axes.map(\.tag))) else {
            throw TypographyError.invalidRequest("Unknown or duplicate axis.")
        }
        let result = axes.map { a in selected.first(where: { $0.tag == a.tag }) ?? AxisCoordinate(tag: a.tag,value: a.defaultValue) }
        do { try check(result) } catch { throw TypographyError.invalidRequest("Invalid axis coordinate.") }
        return result
    }
}
public struct ColorLayer: Codable, Sendable {
    public let rgba: [Int]
    public let bounds: FontBounds
    public let outline: [OutlineCommand]
}
public struct EmojiEntry: Codable, Sendable {
    public let sequence: [String]
    public let label: String
    public let glyphID: Int?
    public let layers: [ColorLayer]
}
public struct EmojiEvidence: Codable, Sendable {
    public let group: String
    public let version: String
    public let page: Int
    public let pageSize: Int
    public let total: Int
    public let entries: [EmojiEntry]

    public static let groups = ["smileys-emotion","people-body","animals-nature","food-drink","travel-places","activities","objects","symbols","flags"]
    func validate() throws {
        guard Self.groups.contains(group), version == "17.0.0", (1...32).contains(pageSize),
              (1...5000).contains(total), (1...5000).contains(page), (page-1)*pageSize < total,
              entries.count == min(pageSize,total-(page-1)*pageSize),
              Set(entries.map(\.sequence)).count == entries.count else {
            throw TypographyError.invalidSnapshot("Invalid emoji catalogue page.")
        }
        var totalCommands = 0
        for entry in entries {
            guard (1...32).contains(entry.sequence.count), !entry.label.isEmpty, entry.label.utf8.count <= 256,
                  (entry.glyphID == nil && entry.layers.isEmpty) ||
                    ((1...65535).contains(entry.glyphID ?? 0) && (1...128).contains(entry.layers.count)) else {
                throw TypographyError.invalidSnapshot("Invalid color sequence evidence.")
            }
            for code in entry.sequence { _ = try ScalarCode.parse(code) }
            for layer in entry.layers {
                guard layer.rgba.count == 4, layer.rgba.allSatisfy({ (0...255).contains($0) }),
                      layer.bounds.valid, (1...8192).contains(layer.outline.count), layer.outline.allSatisfy(\.valid) else {
                    throw TypographyError.invalidSnapshot("Invalid color layer.")
                }
                var open = false
                for c in layer.outline {
                    switch c.kind {
                    case .move:
                        guard !open else { throw TypographyError.invalidSnapshot("Open contour.") }
                        open = true
                    case .close:
                        guard open else { throw TypographyError.invalidSnapshot("Unexpected close.") }
                        open = false
                    default:
                        guard open else { throw TypographyError.invalidSnapshot("Segment outside contour.") }
                    }
                }
                guard !open else { throw TypographyError.invalidSnapshot("Unclosed contour.") }
                totalCommands += layer.outline.count
                guard totalCommands <= 100_000 else { throw TypographyError.resourceLimit("Color outlines") }
            }
        }
    }
}
