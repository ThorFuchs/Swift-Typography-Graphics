import DiagramKit
import Foundation
import TypographyGraphics

extension DiagramLanguage {
    /// A typography specimen: one `SpecimenRequest` in JSON (`Schemas/request.schema.json`).
    public static let typography = DiagramLanguage(id: "typography")!
}

/// Where a ``TypographyDiagramEngine`` gets its fonts.
///
/// The provider resolves exact face identities (reference, SHA-256 and face index) with no
/// platform or font fallback. Its version names the font evidence it serves, so that cached
/// artwork changes when the evidence does.
public struct TypographyDiagramOptions: Sendable {
    /// The font provider.
    public var provider: any FontOutlineProvider
    /// The version of the provider's evidence: 1 to 64 lowercase ASCII letters, digits, `.` or `-`.
    public var providerVersion: String

    /// Options with `provider`, whose evidence has the version `providerVersion`.
    public init(provider: any FontOutlineProvider, providerVersion: String) {
        self.provider = provider
        self.providerVersion = providerVersion
    }

    /// Options that serve portable font snapshots, as `Tools/prepare_request.py` writes them.
    public init(snapshots: [FontSnapshot], providerVersion: String) throws {
        self.init(provider: try SnapshotFontProvider(snapshots), providerVersion: providerVersion)
    }

    func validate() throws(DiagramError) {
        guard DiagramLanguage.isValidIdentifier(providerVersion) else {
            throw .invalidOptions("providerVersion must be 1 to 64 lowercase ASCII letters, digits, . or -")
        }
    }
}

/// Where a specimen came from: the engine, the font evidence and the exact faces.
public struct TypographyProvenance: Sendable, Equatable, Codable {
    /// ``TypographyDiagramEngine/engineVersion``.
    public let engineVersion: String
    /// ``TypographyDiagramOptions/providerVersion``.
    public let providerVersion: String
    /// The specimen profile, such as `typography.geometry.glyph-anatomy`.
    public let profile: String
    /// Every face the request names, in the order it names them.
    public let faces: [FontReference]

    /// The provenance as PDF keywords: `engine=…`, `provider=…`, `profile=…` and one
    /// `face=ref@sha256#index` per face.
    public var keywords: [String] {
        ["engine=\(engineVersion)", "provider=\(providerVersion)", "profile=\(profile)"]
            + faces.map { "face=\($0.ref)@\($0.sha256)#\($0.faceIndex)" }
    }
}

/// A drawn specimen before it becomes artwork. Available on every platform;
/// ``TypographyDiagramEngine/artwork(for:options:)`` adds the PDF on Apple platforms.
public struct TypographyDrawing: Sendable {
    /// The decoded request.
    public let request: SpecimenRequest
    /// The specimen as SVG, exactly as `TypographyRenderer` writes it.
    public let svg: String
    /// The SVG read back as a scene; the PDF draws this.
    public let scene: SpecimenScene
    /// The engine, evidence and faces behind the drawing.
    public let provenance: TypographyProvenance
}

/// Typography specimens as a Swift-DiagramKit engine, so that diagram hosts draw them next to
/// the other engines.
///
/// ```swift
/// let options = try TypographyDiagramOptions(snapshots: snapshots, providerVersion: "snapshot-v1")
/// let registry = try DiagramRegistry([TypographyDiagramEngine.registration(options: options)])
/// let source = try String(contentsOf: url, encoding: .utf8) // a *.typography.json file
/// let language = registry.language(forFileName: url.lastPathComponent)! // .typography
/// let artwork = try await registry.render(DiagramRequest(language: language, source: source))
/// ```
///
/// - Language and fence `typography`, files `*.typography.json`. The source is one
///   `SpecimenRequest`; unknown or null members are rejected.
/// - The profile chooses the projection, the data names the exact faces and scalars, the
///   properties tune the specimen.
/// - `DiagramRequest/style` sets the colors (``TypographyGraphics/SpecimenColors``): page, letters, frames,
///   and accent and palette for measures and marks. Its font and text size are not used, since the
///   request names the faces it shows, and neither are the colors of a color font replaced.
/// - Specimens have an intrinsic size, so `DiagramRequest/chartSize` is not used. Without a
///   style they are drawn for a light background (``descriptor(providerVersion:)`` says so) whatever the appearance.
/// - The SVG is the renderer's own; the PDF draws the same scene with CoreGraphics and exists
///   only on Apple platforms. Elsewhere ``drawing(for:options:)`` gives the SVG and
///   ``artwork(for:options:)`` fails instead of returning an empty PDF.
@MainActor
public final class TypographyDiagramEngine: DiagramEngine {
    /// The version of the engine's output. It changes whenever the artwork for an equal request
    /// and equal font evidence can change.
    public nonisolated static let engineVersion = "typography-graphics-0.4.1"
    /// The package that provides the engine.
    public nonisolated static let packageName = "Swift-Typography-Graphics"
    /// The longest source, in UTF-8 bytes; the limit of `SpecimenRequest.decodeJSON`.
    public nonisolated static let maximumSourceLength = 65_536

    /// The descriptor for options whose evidence has the version `providerVersion`.
    ///
    /// Its engine version is the one every artwork carries, `engineVersion+providerVersion`, so a
    /// render cache keyed on the descriptor changes when the font evidence does.
    public nonisolated static func descriptor(providerVersion: String) -> DiagramEngineDescriptor {
        DiagramEngineDescriptor(
            language: .typography, displayName: "Typography", engineVersion: engineVersion + "+" + providerVersion,
            upstreamVersion: providerVersion, package: packageName, fenceNames: ["typography"],
            fileExtensions: ["typography.json"], sourceFormat: .json, maximumSourceLength: maximumSourceLength,
            supportsDarkAppearance: false)
    }

    /// The registration of an engine with `options`.
    public nonisolated static func registration(options: TypographyDiagramOptions) -> DiagramRegistry.Registration {
        DiagramRegistry.Registration(descriptor: descriptor(providerVersion: options.providerVersion)) {
            TypographyDiagramEngine(options: options)
        }
    }

    /// Where the engine gets its fonts.
    public nonisolated let options: TypographyDiagramOptions

    private var cache: [DiagramRequest: Result<DiagramArtwork, DiagramError>] = [:]
    private var cacheOrder: [DiagramRequest] = []
    /// The most results ``cached(_:)`` keeps.
    public var cacheLimit = 64

    public init(options: TypographyDiagramOptions) {
        self.options = options
    }

    /// Draws the request off the main actor.
    public func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        try Task.checkCancellation()
        guard request.language == .typography else { throw DiagramError.unsupportedLanguage(request.language) }
        if let cached = cache[request] { return try cached.get() }
        let options = options
        let result = await Task.detached(priority: Task.currentPriority) {
            Self.artwork(for: request, options: options)
        }.value
        try Task.checkCancellation()
        if case .failure(let error) = result, error.isTransient { throw error }
        store(result, for: request)
        return try result.get()
    }

    /// The result of an earlier render of an equal request.
    public func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>? {
        cache[request]
    }

    /// Empties the cache.
    public func reset() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    private func store(_ result: Result<DiagramArtwork, DiagramError>, for request: DiagramRequest) {
        guard cacheLimit > 0 else { return }
        if cache.updateValue(result, forKey: request) == nil { cacheOrder.append(request) }
        while cacheOrder.count > cacheLimit { cache[cacheOrder.removeFirst()] = nil }
    }

    // MARK: Drawing

    /// The colors of a document style. A color with alpha counts as the opaque one.
    nonisolated static func colors(of style: DiagramStyle?, finish: SpecimenFinish) throws(DiagramError) -> SpecimenColors {
        guard let style, !style.isEmpty else { return finish == .refined ? .refined : .light }
        do { try style.validate() } catch let error as DiagramError { throw error } catch { throw .invalidOptions("\(error)") }
        func hex(_ c: DiagramColor?) -> String? { c.map { DiagramColor(red: $0.red, green: $0.green, blue: $0.blue).hex } }
        let accent = style.accent ?? style.palette.first
        return SpecimenColors(background: hex(style.background), ink: hex(style.ink), line: hex(style.lineColor), accent: hex(accent),
                              second: hex(style.palette.first { $0 != accent }), finish: finish)
    }

    /// Decodes and draws a request as SVG, synchronously on the calling thread. Available on
    /// every platform.
    ///
    /// - Parameters:
    ///   - finish: How the specimen is finished.
    ///   - showsTitle: Whether a refined specimen has its heading.
    ///   - showsNotes: Whether methods and technical data are in the drawing of a refined specimen.
    public nonisolated static func drawing(for request: DiagramRequest, options: TypographyDiagramOptions, finish: SpecimenFinish = .refined,
                                           showsTitle: Bool = true, showsNotes: Bool = false)
        throws(DiagramError) -> TypographyDrawing {
        guard request.language == .typography else { throw .unsupportedLanguage(request.language) }
        try options.validate()
        if let prefix = request.idPrefix, !isValidIDPrefix(prefix) {
            throw .invalidOptions("idPrefix must be 1 to 64 ASCII letters, digits, - or _, starting with a letter")
        }
        let colors = try colors(of: request.style, finish: finish)
        let bytes = Data(request.source.utf8)
        guard bytes.count <= maximumSourceLength else { throw .tooLong(limit: maximumSourceLength) }
        let specimen: SpecimenRequest
        do {
            specimen = try SpecimenRequest.decodeJSON(bytes)
        } catch {
            throw decodingError(error)
        }
        let svg: String
        do {
            svg = try TypographyRenderer(provider: options.provider, colors: colors, finish: finish, showsTitle: showsTitle, showsNotes: showsNotes).render(specimen)
        } catch let error as TypographyError {
            throw diagramError(error)
        } catch {
            throw .engine("rendering the specimen: \(error)")
        }
        let scene: SpecimenScene
        do {
            scene = try SpecimenScene(svg: svg)
        } catch {
            throw .engine("reading the specimen SVG: \(error)")
        }
        let provenance = TypographyProvenance(engineVersion: engineVersion, providerVersion: options.providerVersion,
                                              profile: specimen.profile.rawValue, faces: faces(of: specimen))
        return TypographyDrawing(request: specimen, svg: svg, scene: scene, provenance: provenance)
    }

    /// Draws a request synchronously on the calling thread: the SVG everywhere, the PDF with
    /// CoreGraphics. Without CoreGraphics the result is `DiagramError/engine(_:)`.
    public nonisolated static func artwork(for request: DiagramRequest, options: TypographyDiagramOptions)
        -> Result<DiagramArtwork, DiagramError> {
        do throws(DiagramError) {
            let drawing = try drawing(for: request, options: options)
            #if canImport(CoreGraphics) && canImport(CoreText)
            let pdf: Data
            do {
                pdf = try SpecimenPDFWriter(keywords: drawing.provenance.keywords).pdf(drawing.scene)
            } catch {
                throw DiagramError.engine("drawing the PDF: \(error)")
            }
            return .success(DiagramArtwork(language: .typography, pdf: pdf, svg: drawing.svg,
                                           width: drawing.scene.width, height: drawing.scene.height,
                                           engineVersion: engineVersion + "+" + options.providerVersion))
            #else
            _ = drawing
            throw DiagramError.engine("PDF output needs CoreGraphics; use drawing(for:options:) for SVG")
            #endif
        } catch {
            return .failure(error)
        }
    }

    // MARK: Helpers

    /// Every face the request names, first mention first.
    nonisolated static func faces(of request: SpecimenRequest) -> [FontReference] {
        var faces: [FontReference] = []
        let named = [request.data.font].compactMap { $0 } + (request.data.fonts ?? []) + (request.data.roles ?? []).map(\.font)
        for face in named where !faces.contains(face) { faces.append(face) }
        return faces
    }

    nonisolated static func isValidIDPrefix(_ prefix: String) -> Bool {
        func isLetter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
        let bytes = Array(prefix.utf8)
        guard (1...64).contains(bytes.count), isLetter(bytes[0]) else { return false }
        return bytes.allSatisfy { isLetter($0) || (48...57).contains($0) || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") }
    }

    nonisolated static func decodingError(_ error: any Error) -> DiagramError {
        switch error {
        case let error as TypographyError:
            return diagramError(error)
        case let DecodingError.typeMismatch(_, context), let DecodingError.valueNotFound(_, context),
             let DecodingError.keyNotFound(_, context), let DecodingError.dataCorrupted(context):
            let path = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
            return .parse(DiagramDiagnostic(message: path.isEmpty ? context.debugDescription : "\(path): \(context.debugDescription)"))
        default:
            return .parse(DiagramDiagnostic(message: "invalid JSON: \(error.localizedDescription)"))
        }
    }

    nonisolated static func diagramError(_ error: TypographyError) -> DiagramError {
        switch error {
        case .invalidRequest(let message): .parse(DiagramDiagnostic(message: message))
        case .profileNotImplemented(let profile): .parse(DiagramDiagnostic(message: "the profile \(profile.rawValue) has no renderer"))
        case .fontUnavailable(let ref): .invalidOptions("missing face \(ref): the font provider has no evidence for it")
        case .fontIdentityMismatch(let ref): .invalidOptions("face \(ref) does not match the provider's exact identity")
        case .invalidSnapshot(let message): .invalidOptions("invalid font evidence: \(message)")
        case .glyphUnavailable(let message), .shapedRunUnavailable(let message):
            .invalidOptions("missing font evidence: \(message)")
        case .resourceLimit(let what): .invalidOptions("resource limit: \(what)")
        }
    }
}
