import Foundation

public struct FontPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    var valid: Bool { x.isFinite && y.isFinite && abs(x) <= 100_000 && abs(y) <= 100_000 }
}

public struct FontBounds: Codable, Equatable, Sendable {
    public let minX: Double
    public let minY: Double
    public let maxX: Double
    public let maxY: Double
    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
    }
    var valid: Bool {
        FontPoint(minX, minY).valid && FontPoint(maxX, maxY).valid &&
        minX <= maxX && minY <= maxY
    }
}

public struct OutlineCommand: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case move, line, quadratic, cubic, close }
    public let kind: Kind
    public let points: [FontPoint]
    public init(_ kind: Kind, _ points: [FontPoint] = []) {
        self.kind = kind; self.points = points
    }

    var valid: Bool {
        let count: Int = switch kind {
        case .move, .line: 1
        case .quadratic: 2
        case .cubic: 3
        case .close: 0
        }
        return points.count == count && points.allSatisfy(\.valid)
    }
}

public struct SnapshotGlyph: Codable, Sendable {
    public let scalar: String
    public let glyphID: Int
    public let advance: Double
    public let bounds: FontBounds?
    public let outline: [OutlineCommand]
    public init(scalar: String, glyphID: Int, advance: Double,
                bounds: FontBounds?, outline: [OutlineCommand]) {
        self.scalar = scalar; self.glyphID = glyphID; self.advance = advance
        self.bounds = bounds; self.outline = outline
    }
}

/// A bounded, explicit, default-instance proof. Its source hash describes the font
/// bytes; this value does not independently authenticate the snapshot producer.
public struct FontSnapshot: Codable, Sendable {
    public let version: Int
    public let identity: FontReference
    public let family: String
    public let style: String
    public let unitsPerEm: Int
    public let ascender: Double
    public let descender: Double
    public let xHeight: Double?
    public let capHeight: Double?
    /// Every requested scalar is listed, including unmapped scalars.
    public let inspectedScalars: [String]
    public let glyphs: [SnapshotGlyph]
    public let shapedRuns: [ShapedRun]?
    public let unicodeVersion: String?
    public let blockCoverage: [BlockCoverage]?
    public let layoutFeatures: LayoutFeatureInventory?
    public let variation: VariationEvidence?
    public let emoji: EmojiEvidence?

    public init(version: Int = 1, identity: FontReference, family: String, style: String,
                unitsPerEm: Int, ascender: Double, descender: Double,
                xHeight: Double? = nil, capHeight: Double? = nil,
                inspectedScalars: [String], glyphs: [SnapshotGlyph], shapedRuns: [ShapedRun]? = nil,
                unicodeVersion: String? = nil, blockCoverage: [BlockCoverage]? = nil,
                layoutFeatures: LayoutFeatureInventory? = nil, variation: VariationEvidence? = nil, emoji: EmojiEvidence? = nil) {
        self.version = version; self.identity = identity; self.family = family
        self.style = style; self.unitsPerEm = unitsPerEm
        self.ascender = ascender; self.descender = descender
        self.xHeight = xHeight; self.capHeight = capHeight
        self.inspectedScalars = inspectedScalars; self.glyphs = glyphs; self.shapedRuns = shapedRuns
        self.unicodeVersion = unicodeVersion; self.blockCoverage = blockCoverage; self.layoutFeatures = layoutFeatures; self.variation = variation; self.emoji = emoji
    }

    public func validate() throws {
        try identity.validate()
        guard (1...6).contains(version),
              (version == 5 ? variation != nil : variation == nil),
              (version == 6 ? emoji != nil : emoji == nil),
              version < 5 || (shapedRuns == nil && glyphs.isEmpty && inspectedScalars.isEmpty),
              version >= 2 || shapedRuns == nil,
              (version == 3 ? (unicodeVersion == UnicodeRepertoire.version && blockCoverage != nil) :
                (version == 4 ? ((blockCoverage == nil && unicodeVersion == nil) || (blockCoverage != nil && unicodeVersion == UnicodeRepertoire.version)) :
                (unicodeVersion == nil && blockCoverage == nil))),
              (version == 4 ? layoutFeatures != nil : layoutFeatures == nil), (16...16384).contains(unitsPerEm),
              !family.isEmpty, family.utf8.count <= 256, style.utf8.count <= 256,
              FontPoint(ascender, descender).valid, ascender > descender,
              (xHeight.map { $0.isFinite && $0 > 0 && $0 <= 100_000 } ?? true),
              (capHeight.map { $0.isFinite && $0 > 0 && $0 <= 100_000 } ?? true),
              inspectedScalars.count <= 512,
              Set(inspectedScalars).count == inspectedScalars.count,
              glyphs.count <= inspectedScalars.count else {
            throw TypographyError.invalidSnapshot("Invalid metadata or snapshot size.")
        }
        let inspected = Set(inspectedScalars)
        for scalar in inspected { _ = try ScalarCode.parse(scalar) }
        var seen = Set<String>()
        var total = 0
        for glyph in glyphs {
            guard inspected.contains(glyph.scalar), seen.insert(glyph.scalar).inserted,
                  (1...65535).contains(glyph.glyphID), glyph.advance.isFinite,
                  (0...100_000).contains(glyph.advance),
                  glyph.outline.count <= 8192,
                  glyph.outline.allSatisfy(\.valid),
                  (glyph.bounds?.valid ?? true),
                  glyph.outline.isEmpty == (glyph.bounds == nil) else {
                throw TypographyError.invalidSnapshot("Invalid glyph: \(glyph.scalar)")
            }
            total += glyph.outline.count
            guard total <= 100_000 else { throw TypographyError.resourceLimit("Outline commands") }
            var open = false
            for command in glyph.outline {
                switch command.kind {
                case .move:
                    guard !open else { throw TypographyError.invalidSnapshot("Unclosed contour") }
                    open = true
                case .close:
                    guard open else { throw TypographyError.invalidSnapshot("Close without contour") }
                    open = false
                default:
                    guard open else { throw TypographyError.invalidSnapshot("Segment without contour") }
                }
            }
            guard !open else { throw TypographyError.invalidSnapshot("Unclosed contour") }
        }
        if let blockCoverage {
            guard !blockCoverage.isEmpty, blockCoverage.count <= UnicodeRepertoire.blocks.count,
                  Set(blockCoverage.map(\.block)).count == blockCoverage.count else {
                throw TypographyError.invalidSnapshot("Invalid block inventory.")
            }
            for coverage in blockCoverage {
                try coverage.validate()
                let block = try UnicodeRepertoire.block(coverage.block)
                let mapped = Set(coverage.mapped)
                for code in inspectedScalars {
                    if block.isEligible(try ScalarCode.parse(code)), mapped.contains(code) != seen.contains(code) {
                        throw TypographyError.invalidSnapshot("Inconsistent cmap and outline evidence.")
                    }
                }
            }
        }
        try layoutFeatures?.validate()
        try variation?.validate()
        try emoji?.validate()
        let runs = shapedRuns ?? []
        guard runs.count <= 32 else { throw TypographyError.resourceLimit("Shaped runs") }
        for (i, run) in runs.enumerated() {
            try run.validate()
            guard version == 4 || (run.key.features ?? []).isEmpty else {
                throw TypographyError.invalidSnapshot("Explicit feature runs require snapshot v4.")
            }
            guard !runs.prefix(i).contains(where: { $0.key.matches(run.key) }) else {
                throw TypographyError.invalidSnapshot("Duplicate shaped run.")
            }
            for glyph in run.glyphs {
                total += glyph.outline.count
                guard total <= 100_000 else { throw TypographyError.resourceLimit("Snapshot outline commands") }
            }
        }
    }
}

/// What a specimen needs to know about one face. Providers that compute on demand read it
/// to decide what to inspect; prepared snapshots already hold their complete evidence.
public struct FontEvidence: Sendable {
    /// Canonical `U+XXXX` codes whose nominal glyphs are inspected.
    public let scalars: [String]
    /// Runs to shape. Keys must be distinct.
    public let runs: [ShapingKey]
    /// IDs of curated Unicode blocks whose complete cmap inventory is needed.
    public let blocks: [String]
    public init(scalars: [String] = [], runs: [ShapingKey] = [], blocks: [String] = []) {
        self.scalars = scalars; self.runs = runs; self.blocks = blocks
    }
}

/// Implementations resolve a complete identity, with no platform or font fallback.
public protocol FontOutlineProvider: Sendable {
    func snapshot(for reference: FontReference) throws -> FontSnapshot
    /// A snapshot that inspects at least `scalars` (canonical `U+XXXX` codes).
    func snapshot(for reference: FontReference, scalars: [String]) throws -> FontSnapshot
    /// A snapshot that holds at least `evidence`. Providers that compute geometry on demand,
    /// such as ``NativeFontProvider``, implement this; prepared snapshots answer with their
    /// complete snapshot.
    func snapshot(for reference: FontReference, evidence: FontEvidence) throws -> FontSnapshot
}

extension FontOutlineProvider {
    public func snapshot(for reference: FontReference, scalars: [String]) throws -> FontSnapshot {
        try snapshot(for: reference)
    }

    public func snapshot(for reference: FontReference, evidence: FontEvidence) throws -> FontSnapshot {
        evidence.runs.isEmpty && evidence.blocks.isEmpty
            ? try snapshot(for: reference, scalars: evidence.scalars) : try snapshot(for: reference)
    }
}

public struct SnapshotFontProvider: FontOutlineProvider {
    private let snapshots: [FontSnapshot]
    public init(_ snapshots: [FontSnapshot]) throws {
        guard snapshots.count <= 32 else { throw TypographyError.resourceLimit("Font snapshots") }
        for snapshot in snapshots { try snapshot.validate() }
        for (index, snapshot) in snapshots.enumerated() {
            guard !snapshots.prefix(index).contains(where: { $0.identity == snapshot.identity }) else {
                throw TypographyError.invalidSnapshot("Duplicate font identity")
            }
        }
        self.snapshots = snapshots
    }
    public func snapshot(for reference: FontReference) throws -> FontSnapshot {
        try reference.validate()
        guard let value = snapshots.first(where: { $0.identity == reference }) else {
            if snapshots.contains(where: { $0.identity.ref == reference.ref }) {
                throw TypographyError.fontIdentityMismatch(reference.ref)
            }
            throw TypographyError.fontUnavailable(reference.ref)
        }
        return value
    }
}
