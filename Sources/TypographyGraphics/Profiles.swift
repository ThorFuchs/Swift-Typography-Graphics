import Foundation

public enum SpecimenProfile: String, Codable, Sendable, CaseIterable {
    case fontCard = "typography.identity.font-card"
    case alphabet = "typography.identity.alphabet"
    case pangram = "typography.identity.pangram"
    case numerals = "typography.identity.numerals"
    case glyphGrid = "typography.repertoire.glyph-grid"
    case unicodeBlock = "typography.repertoire.unicode-block"
    case emojiAtlas = "typography.repertoire.emoji-atlas"
    case coverageMatrix = "typography.repertoire.coverage-matrix"
    case familyGrid = "typography.comparison.family-grid"
    case faceGrid = "typography.comparison.face-grid"
    case superfamily = "typography.comparison.superfamily"
    case waterfall = "typography.comparison.waterfall"
    case typeScale = "typography.comparison.type-scale"
    case glyphAnatomy = "typography.geometry.glyph-anatomy"
    case outlinePoints = "typography.geometry.outline-points"
    case proportions = "typography.geometry.proportions"
    case spacing = "typography.geometry.spacing"
    case kerningPairs = "typography.geometry.kerning-pairs"
    case ligatures = "typography.shaping.ligatures"
    case numeralStyles = "typography.shaping.numeral-styles"
    case diacritics = "typography.shaping.diacritics"
    case featureProof = "typography.shaping.feature-proof"
    case axisStrip = "typography.variation.axis-strip"
    case axisMatrix = "typography.variation.axis-matrix"
    case namedInstances = "typography.variation.named-instances"

    public var family: String { String(rawValue.split(separator: ".")[1]) }
    public var phase: String {
        switch self {
        case .fontCard, .alphabet, .pangram, .numerals, .familyGrid, .faceGrid,
             .superfamily, .waterfall, .typeScale: "TY01"
        case .glyphGrid, .unicodeBlock, .coverageMatrix: "TY02"
        case .glyphAnatomy, .outlinePoints, .proportions, .spacing: "TY03"
        case .emojiAtlas: "TY05"
        default: "TY04"
        }
    }

    /// R0 implementations are independent scalar proofs, not shaped text.
    public var hasR0Renderer: Bool {
        switch self {
        case .fontCard, .alphabet, .numerals, .glyphGrid, .familyGrid, .glyphAnatomy: true
        default: false
        }
    }
    /// TY01 adds all Identity and Comparison profiles to the existing R0 slice.
    public var hasTY01Renderer: Bool {
        hasR0Renderer || [.pangram, .faceGrid, .superfamily, .waterfall, .typeScale].contains(self)
    }
    public var hasTY02Renderer: Bool {
        hasTY01Renderer || [.unicodeBlock, .coverageMatrix, .outlinePoints, .proportions].contains(self)
    }
    public var hasTY03Renderer: Bool {
        hasTY02Renderer || [.spacing, .kerningPairs, .ligatures, .numeralStyles, .diacritics, .featureProof].contains(self)
    }
    public var hasTY04Renderer: Bool { hasTY03Renderer || [.axisStrip, .axisMatrix, .namedInstances].contains(self) }
    public var hasTY05Renderer: Bool { hasTY04Renderer || self == .emojiAtlas }

}

public enum TypographyError: Error, Equatable, Sendable {
    case invalidRequest(String)
    case invalidSnapshot(String)
    case fontUnavailable(String)
    case fontIdentityMismatch(String)
    case profileNotImplemented(SpecimenProfile)
    case glyphUnavailable(String)
    case shapedRunUnavailable(String)
    case resourceLimit(String)
}

public struct FontReference: Codable, Equatable, Sendable {
    public let ref: String
    public let sha256: String
    public let faceIndex: Int

    public init(ref: String, sha256: String, faceIndex: Int = 0) {
        self.ref = ref
        self.sha256 = sha256
        self.faceIndex = faceIndex
    }

    func validate() throws {
        guard !ref.isEmpty, ref.utf8.count <= 120,
              sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              (0...65535).contains(faceIndex) else {
            throw TypographyError.invalidRequest("Font reference requires an exact SHA-256 and face index.")
        }
    }
}

/// R1 bounded single-direction Western/Greek sample. No implicit normalization.
public struct TextSample: Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, preset }
    public let kind: Kind
    public let value: String
    public let language: String?
    public let script: String?
    public init(kind: Kind, value: String, language: String? = nil, script: String? = nil) {
        self.kind = kind; self.value = value; self.language = language; self.script = script
    }

    public func resolved(features: [FeatureSetting] = []) throws -> ShapingKey {
        let defaults: (String, String, String)
        switch kind {
        case .text: defaults = (value, "en", "Latn")
        case .preset:
            switch value {
            case "sample.pangram.en": defaults = ("The quick brown fox jumps over the lazy dog.", "en", "Latn")
            case "sample.pangram.de": defaults = ("Victor jagt zwölf Boxkämpfer quer über den großen Sylter Deich.", "de", "Latn")
            case "sample.mixed-case": defaults = ("Aa Bb Gg Qq Rr", "en", "Latn")
            case "sample.confusables": defaults = ("Il1 O0 S5 B8", "en", "Latn")
            case "sample.financial": defaults = ("€ 12.345,67 · $ 890.50", "en", "Latn")
            case "sample.greek": defaults = ("ΑΒΓΔΩ αβγδω", "el", "Grek")
            case "sample.math-inline": defaults = ("± × ÷ ≠ ≤ ≥ ∞ ≈", "en", "Latn")
            case "sample.kerning": defaults = ("AV WA To Ta Yo", "en", "Latn")
            default: throw TypographyError.invalidRequest("Unknown sample preset: \(value)")
            }
        }
        try FeatureSetting.validate(features)
        let key = ShapingKey(text: defaults.0, language: language ?? defaults.1, script: script ?? defaults.2,
                             features: features.sorted { $0.tag < $1.tag })
        try key.validate()
        return key
    }
}

public struct ShapingKey: Codable, Sendable {
    public let text: String
    public let language: String
    public let script: String
    public let features: [FeatureSetting]?
    public init(text: String, language: String, script: String, features: [FeatureSetting] = []) {
        self.text = text; self.language = language; self.script = script
        self.features = features.isEmpty ? nil : features
    }
    func matches(_ other: ShapingKey) -> Bool {
        text.utf8.elementsEqual(other.text.utf8) && language == other.language && script == other.script && (features ?? []) == (other.features ?? [])
    }
    func validate() throws {
        let settings = features ?? []
        try FeatureSetting.validate(settings)
        guard settings == settings.sorted(by: { $0.tag < $1.tag }),
              (1...512).contains(text.utf8.count),
              (1...32).contains(language.utf8.count),
              language.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
              ["Latn", "Grek"].contains(script),
              text.unicodeScalars.allSatisfy({ scalar in
                  let v = scalar.value
                  guard scalar.properties.generalCategory != .format else { return false }
                  // Explicit LTR Western/Greek scope; no controls, bidi formatting or emoji.
                  return (32...126).contains(v) || (0xa0...0x24f).contains(v)
                      || (0x300...0x3ff).contains(v) || (0x1e00...0x1fff).contains(v)
                      || (0x2010...0x2027).contains(v) || (0x2030...0x205e).contains(v)
                      || (0x2070...0x209f).contains(v) || (0x20a0...0x20cf).contains(v)
                      || (0x2100...0x22ff).contains(v) || (0x2500...0x25ff).contains(v)
              }) else { throw TypographyError.invalidRequest("Expected bounded LTR Western/Greek sample.") }
    }
}

public struct TypeRole: Codable, Sendable {
    public let role: String
    public let font: FontReference
    public let size: Double
    public let sample: TextSample
    public let lineHeight: Double?
    public init(role: String, font: FontReference, size: Double, sample: TextSample, lineHeight: Double? = nil) {
        self.role = role; self.font = font; self.size = size; self.sample = sample; self.lineHeight = lineHeight
    }
}

public struct SpecimenData: Codable, Sendable {
    public let font: FontReference?
    public let fonts: [FontReference]?
    public let scalars: [String]?
    public let glyph: String?
    public let sample: TextSample?
    public let sizes: [Double]?
    public let roles: [TypeRole]?
    public let superfamily: String?
    public let block: String?
    public let blocks: [String]?
    public let unicodeVersion: String?
    public let probe: String?
    public let samples: [TextSample]?
    public let trials: [FeatureTrial]?
    public let x: AxisSampling?
    public let y: AxisSampling?
    public let fixed: [AxisCoordinate]?
    public let instances: [Int]?
    public let emojiGroup: String?
    public let emojiVersion: String?
    public init(font: FontReference? = nil, fonts: [FontReference]? = nil,
                scalars: [String]? = nil, glyph: String? = nil, sample: TextSample? = nil,
                sizes: [Double]? = nil, roles: [TypeRole]? = nil, superfamily: String? = nil,
                block: String? = nil, blocks: [String]? = nil, unicodeVersion: String? = nil, probe: String? = nil,
                samples: [TextSample]? = nil, trials: [FeatureTrial]? = nil,
                x: AxisSampling? = nil, y: AxisSampling? = nil, fixed: [AxisCoordinate]? = nil,
                instances: [Int]? = nil, emojiGroup: String? = nil, emojiVersion: String? = nil) {
        self.font = font; self.fonts = fonts; self.scalars = scalars; self.glyph = glyph
        self.sample = sample; self.sizes = sizes; self.roles = roles; self.superfamily = superfamily
        self.block = block; self.blocks = blocks; self.unicodeVersion = unicodeVersion; self.probe = probe
        self.samples = samples; self.trials = trials
        self.x = x; self.y = y; self.fixed = fixed; self.instances = instances
        self.emojiGroup = emojiGroup; self.emojiVersion = emojiVersion
    }
}

public struct SpecimenProperties: Codable, Sendable {
    public let columns: Int?
    public let emSize: Double?
    public let showCodepoints: Bool?
    public let page: Int?
    public let rowsPerPage: Int?
    public let normalization: ProportionNormalization?
    public let showHandles: Bool?
    public let pageSize: Int?
    public init(columns: Int? = nil, emSize: Double? = nil, showCodepoints: Bool? = nil,
                page: Int? = nil, rowsPerPage: Int? = nil, normalization: ProportionNormalization? = nil,
                showHandles: Bool? = nil, pageSize: Int? = nil) {
        self.columns = columns; self.emSize = emSize; self.showCodepoints = showCodepoints
        self.page = page; self.rowsPerPage = rowsPerPage; self.normalization = normalization; self.showHandles = showHandles; self.pageSize = pageSize
    }
}

public struct SpecimenRequest: Codable, Sendable {
    public let profile: SpecimenProfile
    public let data: SpecimenData
    public let properties: SpecimenProperties
    public init(profile: SpecimenProfile, data: SpecimenData,
                properties: SpecimenProperties = .init()) {
        self.profile = profile; self.data = data; self.properties = properties
    }
}

public enum ScalarCode {
    public static func parse(_ code: String) throws -> UInt32 {
        guard code.utf8.count >= 6, code.utf8.count <= 8,
              code.hasPrefix("U+"),
              code.dropFirst(2).utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
              let value = UInt32(code.dropFirst(2), radix: 16),
              Unicode.Scalar(value) != nil,
              canonical(value) == code else {
            throw TypographyError.invalidRequest("Expected canonical Unicode scalar: \(code)")
        }
        return value
    }

    public static func canonical(_ value: UInt32) -> String {
        let hex = String(value, radix: 16, uppercase: true)
        return "U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }
}

extension SpecimenRequest {
    /// JSON entry point for the R0 strict envelope. JSONDecoder itself ignores
    /// unknown fields, so reject them before decoding. Semantic checks are in render().
    public static func decodeJSON(_ bytes: Data) throws -> SpecimenRequest {
        guard bytes.count <= 65_536 else { throw TypographyError.resourceLimit("Request JSON") }
        let value = try JSONSerialization.jsonObject(with: bytes)
        func object(_ value: Any?, allowed: Set<String>) throws -> [String: Any] {
            guard let obj = value as? [String: Any], Set(obj.keys).isSubset(of: allowed),
                  !obj.values.contains(where: { $0 is NSNull }) else {
                throw TypographyError.invalidRequest("Unexpected/null JSON member.")
            }
            return obj
        }
        let root = try object(value, allowed: ["profile", "data", "properties"])
        let data = try object(root["data"], allowed: ["font", "fonts", "scalars", "glyph", "sample", "sizes", "roles", "superfamily", "block", "blocks", "unicodeVersion", "probe", "samples", "trials", "x", "y", "fixed", "instances", "emojiGroup", "emojiVersion"])
        _ = try object(root["properties"], allowed: ["columns", "emSize", "showCodepoints", "page", "rowsPerPage", "normalization", "showHandles", "pageSize"])
        for key in ["x", "y"] {
            if let axis = data[key] { _ = try object(axis, allowed: ["tag", "values"]) }
        }
        if let fixed = data["fixed"] as? [Any] {
            for c in fixed { _ = try object(c, allowed: ["tag", "value"]) }
        }
        if let font = data["font"] { _ = try object(font, allowed: ["ref", "sha256", "faceIndex"]) }
        if let fonts = data["fonts"] as? [Any] {
            for font in fonts { _ = try object(font, allowed: ["ref", "sha256", "faceIndex"]) }
        }
        if let sample = data["sample"] {
            _ = try object(sample, allowed: ["kind", "value", "language", "script"])
        }
        if let samples = data["samples"] as? [Any] {
            for sample in samples { _ = try object(sample, allowed: ["kind", "value", "language", "script"]) }
        }
        if let trials = data["trials"] as? [Any] {
            for trial in trials {
                let t = try object(trial, allowed: ["label", "features"])
                if let features = t["features"] as? [Any] {
                    for setting in features { _ = try object(setting, allowed: ["tag", "value"]) }
                }
            }
        }
        if let roles = data["roles"] as? [Any] {
            for role in roles {
                let r = try object(role, allowed: ["role", "font", "size", "sample", "lineHeight"])
                _ = try object(r["font"], allowed: ["ref", "sha256", "faceIndex"])
                _ = try object(r["sample"], allowed: ["kind", "value", "language", "script"])
            }
        }
        return try JSONDecoder().decode(SpecimenRequest.self, from: bytes)
    }
}
