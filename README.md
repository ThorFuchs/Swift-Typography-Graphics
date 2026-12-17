# Swift-Typography-Graphics

Static, declarative typography specimens for the Swift Graphics ecosystem: type cards, character atlases, font comparisons, glyph anatomy, and eventually shaping and variable-font studies. The font itself is the subject of the visualization.

**TY-R0 — source candidate, not a released or qualified package.** 25 profiles registered in six semantic families. The initial renderer implements six bounded, independent-scalar outline specimens. It does not claim general text shaping, full TY01 completion, or production font admission.

| R0 profile | Output |
|---|---|
| `typography.identity.font-card` | Hero glyphs with font family/style |
| `typography.identity.alphabet` | Latin uppercase/lowercase proof |
| `typography.identity.numerals` | Digit inventory |
| `typography.repertoire.glyph-grid` | Explicit scalar rows, including missing/empty/uninspected states |
| `typography.comparison.family-grid` | Same scalars across font faces at equal em |
| `typography.geometry.glyph-anatomy` | Actual ink bounds, baseline, advance and available vertical metrics |

All other 19 profiles are planned and fail closed at the renderer. The exact R0 JSON request surface is narrower than the target architecture: an exact font source hash and face index, direct Unicode scalar mapping, fixed default font instance, bounded canvas and monochrome outlines. No implicit font fallback, synthetic bold/italic, arbitrary SVG injection, automatic shaping or runtime font downloading.

## Design

- [TY-R0 architecture and 25-profile plan](Design/TY-R0.md)
- [Machine-readable profile registry](Catalog/profiles.json)
- [R0 request schema (JSON Schema 2020-12)](Schemas/request.schema.json)
- [Implementation and qualification](Design/TY-R0-Implementation.md)

Swift 6.4; minimum macOS 15 and iOS 18. Linux is a primary target. WASI remains a capability gate. The source-only Swift package has no external runtime dependencies. The eventual shared font resolver and style bridge belong to [Swift-Graphics-Design](https://github.com/ThorFuchs/Swift-Graphics-Design); its current font metadata is not yet a qualified binary catalogue. This package does not duplicate its fonts.

## Try a real outline study

Use externally obtained, licensed font files and their independently trusted SHA-256 values. The host-only Python helper extracts bounded monochrome outline snapshots from the exact files. These are not font binaries and are not themselves a cryptographic attestation by a trusted producer; production admission is a separate gate.

```sh
python3 -m pip install -r Tools/requirements.txt
python3 Tools/make_study.py --out /tmp/ty-study \
  --first /path/to/first.ttf --first-sha EXPECTED_SHA256 --first-ref sans.default \
  --second /path/to/second.ttf --second-sha EXPECTED_SHA256 --second-ref serif.classical
swift test
bash Tools/render_study.sh /tmp/ty-study
```

Per-profile JSON requests, source manifest identities and generated SVGs live in that study directory. Font glyphs are drawn as actual SVG paths from the explicit snapshot, not as browser-selected fonts. Label typography uses an unpinned generic sans-serif in R0; it is not part of the specimen measurement and does not qualify as a deterministic cross-platform design-token render.

```swift
import TypographyGraphics
import Foundation

let request = try SpecimenRequest.decodeJSON(requestJSON)
let snapshot = try JSONDecoder().decode(FontSnapshot.self, from: snapshotJSON)
let provider = try SnapshotFontProvider([snapshot])
let svg = try TypographyRenderer(provider: provider).render(request)
```

See [examples](Examples/README.md) for precise request shapes and limits.

## License

Apache-2.0 for original code and documentation. No third-party font programs or generated outline snapshots are distributed by this baseline; font licensing and provenance remain the responsibility of the resource provider.
