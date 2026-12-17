import Foundation

/// A curated, frozen subset of Unicode blocks; not a claim of whole-UCD coverage.
public struct UnicodeBlock: Sendable {
    public let id: String
    public let name: String
    public let first: UInt32
    public let last: UInt32
    let eligible: [ClosedRange<UInt32>]
    let nonprinting: [ClosedRange<UInt32>]
    public var denominator: Int { eligible.reduce(0) { $0 + Int($1.upperBound - $1.lowerBound + 1) } }
    public func isEligible(_ value: UInt32) -> Bool { eligible.contains { $0.contains(value) } }
    public func isNonprinting(_ value: UInt32) -> Bool { nonprinting.contains { $0.contains(value) } }
    public var eligibleScalars: [String] { eligible.flatMap { $0.map(ScalarCode.canonical) } }

    /// One-based, complete 16-position hex rows. The last page may be shorter.
    public func page(_ page: Int, rows: Int) throws -> ClosedRange<UInt32> {
        guard (1...16).contains(rows), (1...256).contains(page) else {
            throw TypographyError.invalidRequest("Atlas page or rowsPerPage out of bounds.")
        }
        let offset = UInt32((page - 1) * rows * 16)
        guard offset <= last - first else { throw TypographyError.invalidRequest("Atlas page does not exist.") }
        let start = first + offset
        return start...min(last, start + UInt32(rows * 16 - 1))
    }
}
public enum UnicodeRepertoire {
    public static func block(_ id: String) throws -> UnicodeBlock {
        guard let block = blocks.first(where: { $0.id == id }) else {
            throw TypographyError.invalidRequest("Unknown curated Unicode block: " + id)
        }
        return block
    }
}
/// Complete cmap inventory for the declared blocks (not outline or shaping evidence).
/// Omitted eligible positions in a listed block are unmapped; omitted blocks are unknown.
public struct BlockCoverage: Codable, Sendable {
    public let block: String
    public let mapped: [String]
    public init(block: String, mapped: [String]) { self.block = block; self.mapped = mapped }
    func validate() throws {
        let definition = try UnicodeRepertoire.block(block)
        guard mapped.count <= definition.denominator, Set(mapped).count == mapped.count else {
            throw TypographyError.invalidSnapshot("Duplicate or oversized block mapping.")
        }
        for code in mapped {
            guard definition.isEligible(try ScalarCode.parse(code)) else {
                throw TypographyError.invalidSnapshot("Mapped scalar outside eligible block: " + code)
            }
        }
    }
}
public enum ProportionNormalization: String, Codable, Sendable, CaseIterable {
    case equalEm = "equal-em"
    case inkHeight = "ink-height"
    case capHeight = "cap-height"
    case xHeight = "x-height"
}
