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
}

public enum TypographyError: Error, Equatable, Sendable {
    case invalidRequest(String)
    case invalidSnapshot(String)
    case fontUnavailable(String)
    case fontIdentityMismatch(String)
    case profileNotImplemented(SpecimenProfile)
    case glyphUnavailable(String)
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

public struct SpecimenData: Codable, Sendable {
    public let font: FontReference?
    public let fonts: [FontReference]?
    public let scalars: [String]?
    public let glyph: String?
    public init(font: FontReference? = nil, fonts: [FontReference]? = nil,
                scalars: [String]? = nil, glyph: String? = nil) {
        self.font = font; self.fonts = fonts; self.scalars = scalars; self.glyph = glyph
    }
}

public struct SpecimenProperties: Codable, Sendable {
    public let columns: Int?
    public let emSize: Double?
    public let showCodepoints: Bool?
    public init(columns: Int? = nil, emSize: Double? = nil, showCodepoints: Bool? = nil) {
        self.columns = columns; self.emSize = emSize; self.showCodepoints = showCodepoints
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
        let data = try object(root["data"], allowed: ["font", "fonts", "scalars", "glyph"])
        _ = try object(root["properties"], allowed: ["columns", "emSize", "showCodepoints"])
        if let font = data["font"] { _ = try object(font, allowed: ["ref", "sha256", "faceIndex"]) }
        if let fonts = data["fonts"] as? [Any] {
            for font in fonts { _ = try object(font, allowed: ["ref", "sha256", "faceIndex"]) }
        }
        return try JSONDecoder().decode(SpecimenRequest.self, from: bytes)
    }
}
