import Foundation

/// A full-run OpenType feature override, with exact ASCII tag and nonnegative value.
public struct FeatureSetting: Codable, Equatable, Sendable {
    public let tag: String
    public let value: Int
    public init(_ tag: String, _ value: Int) { self.tag = tag; self.value = value }
    static func validTag(_ tag: String) -> Bool {
        tag.utf8.count == 4 && tag.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }
    }
    static func validate(_ settings: [FeatureSetting]) throws {
        guard settings.count <= 12, Set(settings.map(\.tag)).count == settings.count,
              settings.allSatisfy({ validTag($0.tag) && (0...65535).contains($0.value) }) else {
            throw TypographyError.invalidRequest("Expected distinct four-character feature tags and values 0...65535.")
        }
    }
}

public struct FeatureTrial: Codable, Sendable {
    public let label: String
    public let features: [FeatureSetting]
    public init(label: String, features: [FeatureSetting]) { self.label = label; self.features = features }
}

/// Face-wide advertised GSUB/GPOS tags, not script/language or effective-lookup claims.
public struct LayoutFeatureInventory: Codable, Sendable {
    public let gsub: [String]
    public let gpos: [String]
    public let legacyKern: Bool
    public init(gsub: [String], gpos: [String], legacyKern: Bool) {
        self.gsub = gsub; self.gpos = gpos; self.legacyKern = legacyKern
    }
    func validate() throws {
        for tags in [gsub, gpos] {
            guard tags.count <= 1024, Set(tags).count == tags.count,
                  tags.allSatisfy(FeatureSetting.validTag) else {
                throw TypographyError.invalidSnapshot("Invalid advertised layout tag inventory.")
            }
        }
    }
    func sources(_ tag: String) -> String {
        var list: [String] = []
        if gsub.contains(tag) { list.append("GSUB") }
        if gpos.contains(tag) { list.append("GPOS") }
        if tag == "kern", legacyKern { list.append("kern table") }
        return list.isEmpty ? "not listed" : list.joined(separator: "+")
    }
}

enum OpenTypeStudy {
    static func trials(for profile: SpecimenProfile) -> [FeatureTrial] {
        switch profile {
        case .kerningPairs:
            [.init(label: "Kerning off", features: [.init("kern", 0)]),
             .init(label: "Kerning on", features: [.init("kern", 1)])]
        case .ligatures:
            [.init(label: "Ligatures off", features: [.init("liga",0),.init("clig",0),.init("dlig",0)]),
             .init(label: "Standard", features: [.init("liga",1),.init("clig",1),.init("dlig",0)]),
             .init(label: "Discretionary", features: [.init("liga",1),.init("clig",1),.init("dlig",1)])]
        case .numeralStyles:
            [.init(label: "Lining / tabular", features: [.init("lnum",1),.init("onum",0),.init("pnum",0),.init("tnum",1)]),
             .init(label: "Lining / proportional", features: [.init("lnum",1),.init("onum",0),.init("pnum",1),.init("tnum",0)]),
             .init(label: "Oldstyle / tabular", features: [.init("lnum",0),.init("onum",1),.init("pnum",0),.init("tnum",1)]),
             .init(label: "Oldstyle / proportional", features: [.init("lnum",0),.init("onum",1),.init("pnum",1),.init("tnum",0)])]
        case .diacritics:
            [.init(label: "Mark positioning off", features: [.init("mark",0),.init("mkmk",0)]),
             .init(label: "Mark positioning on", features: [.init("mark",1),.init("mkmk",1)])]
        default: []
        }
    }
}
