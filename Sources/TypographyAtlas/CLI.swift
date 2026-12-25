import Foundation
import TypographyGraphics

@main
struct TypographyAtlas {
    static func main() throws {
        let all = Array(CommandLine.arguments.dropFirst())
        let flags = Set(all.filter { $0.hasPrefix("--") }), args = all.filter { !$0.hasPrefix("--") }
        guard flags.isSubset(of: ["--refined", "--dark", "--notes", "--no-title"]), flags.isEmpty || flags.contains("--refined") else {
            throw TypographyError.invalidRequest("Options: --refined, and with it --dark, --notes and --no-title")
        }
        guard args.count >= 3, args.count <= 34 else {
            throw TypographyError.invalidRequest("Usage: typography-atlas [--refined [--dark] [--notes] [--no-title]] REQUEST.json OUTPUT.svg SNAPSHOT.json [SNAPSHOT.json ...]")
        }
        func read(_ path: String, maximum: Int) throws -> Data {
            let url = URL(fileURLWithPath: path)
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: maximum + 1) ?? Data()
            guard data.count <= maximum else { throw TypographyError.resourceLimit(path) }
            return data
        }
        let decoder = JSONDecoder()
        let request = try SpecimenRequest.decodeJSON(read(args[0], maximum: 65_536))
        let snapshots = try args.dropFirst(2).map {
            try decoder.decode(FontSnapshot.self, from: read($0, maximum: 16_000_000))
        }
        let provider = try SnapshotFontProvider(snapshots)
        let svg = try TypographyRenderer(
            provider: provider, colors: flags.contains("--dark") ? .refinedDark : .light, finish: flags.contains("--refined") ? .refined : .plain,
            showsTitle: !flags.contains("--no-title"), showsNotes: flags.contains("--notes")).render(request)
        let out = URL(fileURLWithPath: args[1])
        try Data(svg.utf8).write(to: out, options: .withoutOverwriting)
        print("Rendered \(request.profile.rawValue): \(out.path)")
    }
}
