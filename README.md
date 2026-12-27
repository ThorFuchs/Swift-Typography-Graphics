# Swift-Typography-Graphics

Static declarative typography specimens for the Swift Graphics ecosystem:
type cards, character atlases, font comparisons and glyph anatomy. The font
itself is the subject of the visualization.

**TY01 Powerwave (historical baseline) — source candidate, not a released package.** All nine
Identity and Comparison profiles plus the two early R0 Repertoire/Geometry
profiles are implemented at the bounded monochrome proof scope.

| Profile | Projection |
|---|---|
| `identity.font-card` | Hero glyphs or shaped sample |
| `identity.alphabet` | Latin character inventory |
| `identity.pangram` | English/German or custom LTR sample |
| `identity.numerals` | Digits and custom scalar inventory |
| `comparison.family-grid` | Same scalars or text at equal em |
| `comparison.face-grid` | Common family, exact face list |
| `comparison.superfamily` | Explicit group and member list |
| `comparison.waterfall` | Fixed sample at increasing px sizes |
| `comparison.type-scale` | Ordered roles, faces, sizes and line heights |
| `repertoire.glyph-grid` | Unicode scalar grid and missing states |
| `geometry.glyph-anatomy` | Actual ink bounds, baseline and glyph metrics |

At TY01, 14 further profiles remained planned. TY02–TY05 below extend the full catalogue;
the six original R0 scalar modes remain supported.

- [TY-R0 architecture and 25-profile plan](Design/TY-R0.md)
- [TY01 implementation and qualification](Design/TY01-Powerwave.md)
- [Machine-readable profile registry](Catalog/profiles.json)
- [Request schema (JSON Schema 2020-12)](Schemas/request.schema.json)
- [Sample preset library](Catalog/sample-presets.json)

Swift 6.4; minimum macOS 15 and iOS 18. Linux is a primary target. WASI is
a separate capability gate. Original font resources and style semantics
belong to [Swift-Graphics-Design](https://github.com/ThorFuchs/Swift-Graphics-Design);
this package does not duplicate its fonts.

## Render a real specimen

Host preparation requires Python dependencies in `Tools/requirements.txt`
and an installed HarfBuzz shared library (e.g. `libharfbuzz0b` on Ubuntu,
`brew install harfbuzz` on macOS; set `TYPOGRAPHY_HARFBUZZ_LIBRARY` to an
explicit library path if discovery fails). It uses exact source hashes and
FontTools to construct typed output contours. No automatic font installation.

1. Declare the specimen in JSON against `Schemas/request.schema.json`.
2. Provide an explicit font file manifest (JSON array, each element contains
   `identity` = the same `ref`, `sha256`, `faceIndex` as in the request,
   and `path` = relative to the manifest or absolute local font path).
3. Generate snapshots and render through the Swift executable:

```sh
python3 -m pip install -r Tools/requirements.txt
swift test
python3 Tools/prepare_request.py request.json font-files.json \
  --out /tmp/ty-specimen --native
```

Without `--native`, the preparation stage is independent of Swift.
The resulting SVG contains actual outlines and positioned glyphs rather
than platform-selected specimen text. The Swift renderer is dependency-free.

## Finish

`TypographyRenderer(provider:colors:finish:showsTitle:showsNotes:)` draws two finishes. `.refined` is
the default: it sets the labels in Inter, uses soft areas instead of frames, rounds the numbers and is
only as large as its content; the letters are the same outlines. `showsTitle` and `showsNotes` put the
heading and the technical data into the drawing or leave them to the document. The SVG's description always
has the notes. `SpecimenColors.refinedDark` is the dark sheet, and any document colors work too.

`.plain` has framed cells and every technical line, as in 0.3.

The command line tool takes `--dark`, `--notes` and `--no-title`, or `--plain`. The DiagramKit engine draws the
refined finish too; `TypographyDiagramEngine.drawing(for:options:finish:showsTitle:showsNotes:)` takes both.

## Colour emoji

`ColorGlyphRun` draws the vector artwork of a colour font (COLR version 0 and 1) from Swift-Typography:

```swift
let face = try resolver.outlineFace(FaceRequest(.familyID("blobmoji-2"), size: 12, resourceKind: .emoji))
let run = try ColorGlyphRun("👩🏽‍🚀🇩🇪", face: face)
run.draw(in: context, at: origin, size: 32, flipped: true)  // CGContext, for example from SwiftUI's Canvas
let document = run.svg(size: 32)                             // every platform
```

Link the font pack that holds the family, here `FontPackEmoji`. The SVG needs a viewer that supports masks and
`mix-blend-mode`. Emoji stored as pictures, such as Noto 3D Emoji, are refused with the format's name. Sweep gradients,
repeated gradients and the modes source-out, atop, xor and plus throw `ColorGlyphDrawingError`; no packed font uses them.

## Use as a DiagramKit engine

The `TypographyDiagrams` product registers the specimens with
[Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit) 0.3, so diagram hosts draw them
next to Mermaid, Vega-Lite and the other engines. The language and fence are `typography`; files
end in `.typography.json`. The source is one `SpecimenRequest`, decoded strictly as above.

```swift
import DiagramKit
import TypographyDiagrams

let options = try TypographyDiagramOptions(snapshots: snapshots, providerVersion: "swift-fonts.d7ea8b1.snapshot-v1")
let registry = try DiagramRegistry([TypographyDiagramEngine.registration(options: options)])
let language = registry.language(forFileName: "source-sans-3-grid.typography.json")! // .typography
let artwork = try await registry.render(DiagramRequest(language: language, source: source))
```

- Fonts come from a `FontOutlineProvider` with exact identities and no fallback. The provider
  version names its evidence and goes into the descriptor's `upstreamVersion` and the artwork's
  `engineVersion`. `NativeFontProvider` draws 16 profiles from the
  fonts Swift-Fonts links; `SnapshotFontProvider` draws all 25 from prepared snapshots.
- The SVG is the renderer's own. The PDF draws the same scene with CoreGraphics: one page of the
  SVG's size, glyph outlines as vector paths and labels in Helvetica. Its keywords record the
  engine, provider and every face (`face=ref@sha256#index`). Linux keeps the SVG through
  `TypographyDiagramEngine.drawing(for:options:)`; `render` fails there instead of returning an
  empty PDF.
- `SpecimenScene` reads only the SVG subset the renderer writes and rejects anything else, so the
  PDF never drops what the SVG shows. CI reads all study SVGs of TY01–TY05 (25 profiles).
- Specimens have their own size and are drawn for a light background, so `chartSize` and the
  appearance do not change them. A document `style` sets page, letters, frames, measures and marks
  (`SpecimenColors`), light or dark; the faces and sizes stay those of the request, and a color font
  keeps its colors.
- Errors are `DiagramError`s: malformed or unknown JSON is `.parse`, a missing face, identity
  mismatch, missing glyph evidence or resource limit is `.invalidOptions`, an oversized source is
  `.tooLong`. Cancellation is honoured before and after drawing.

Swift-VectorKit was evaluated for the PDF and is not used: its prebuilt Rust bridge is a binary
target that SwiftPM resolves for every platform, and the specimen SVG needs no general converter.

The [shared gallery cells](Examples/Galleries/README.md) run through the registry in the
`DiagramKit adapter` workflow on Linux and macOS, and the two hosts' output is compared.

## Generate all 11 specimens from real fonts

Use two distinct fonts and a real second cut of the first family.
Obtain expected SHA-256 values independently from trusted source locks.

```sh
python3 Tools/make_ty01_study.py --out /tmp/ty-study \
  --first /path/to/regular.ttf --first-sha EXPECTED_SHA256 --first-ref sans.default \
  --cut /path/to/bold.ttf --cut-sha EXPECTED_SHA256 --cut-ref sans.bold \
  --second /path/to/serif.ttf --second-sha EXPECTED_SHA256 --second-ref serif.classical \
  --group "Declared superfamily"
bash Tools/render_ty01_study.sh /tmp/ty-study
```

The superfamily membership is caller-attested in this wave. Do not assign
unrelated families to an asserted superfamily. The controlled CI study uses
DejaVu Sans, Sans Bold and Serif, which are engineering test inputs and not
production font-admission results.

```swift
import TypographyGraphics
import Foundation

let request = try SpecimenRequest.decodeJSON(requestJSON)
let snapshots = try snapshotJSONs.map { try JSONDecoder().decode(FontSnapshot.self, from: $0) }
let provider = try SnapshotFontProvider(snapshots)
let svg = try TypographyRenderer(provider: provider).render(request)
```

See [examples](Examples/README.md) for request shape. The runtime validates
typed geometry and exact snapshot identity; the trusted host provider performs
font parsing and shaping. This is not yet a native runtime font loader.
Current shapes are explicit Western/Greek horizontal LTR, default features,
default instance, mono outlines; color glyphs and missing glyphs fail closed.
Header and metadata labels remain generic sans-serif editorial placeholders,
not shared design-token-qualified text.

## Releases

The version is in [VERSION](VERSION). Merging a pull request that changes it lets
`.github/workflows/release.yml` create the tag and the GitHub release. Depend on the
package with `.package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", from: "0.5.0")`
and use `TypographyDiagrams` for the DiagramKit engine. It depends on Swift-Typography 0.3
and Swift-DiagramKit 0.3 or later, up to the next major version.

## Qualify

Run `Tools/qualify_ty01.py FIRST.ttf CUT.ttf SECOND.ttf --out NEW_DIR --native`
on a Swift 6.4-qualified host. Local host evidence is in the TY01 ledger;
the Linux CI workflow runs the native tests and renders all 11 SVGs.

## License

Apache-2.0 for original code and documentation. No third-party font programs
or derived outline snapshots distributed in this baseline. Font licensing,
source lock and admission remain the resource provider's responsibility.

### TY02 — atlas and geometry
The four TY02 renderers and existing atlas enhancements are documented in
[TY02 Powerwave](Design/TY02-Powerwave.md). The registry now exposes 15 of 25 source-candidate
profiles. Use the same exact-file manifest and Tools/prepare_request.py as TY01.
For example, the data of repertoire.unicode-block accepts font, block
(e.g. "greek-and-coptic") and unicodeVersion "15.0.0"; properties page and
rowsPerPage choose the complete hex page. repertoire.coverage-matrix uses fonts,
blocks and unicodeVersion, and derives exact cmap counts from snapshot v3.
The [curated Unicode catalogue](Catalog/unicode-repertoire.json) pins its inclusion
policy and named probes. Host qualification: Tools/qualify_ty02.py FIRST CUT SECOND
--out NEW_DIRECTORY; add --native after swift build. The TY02 CI artifact includes
the new 13 SVGs and the 11 TY01 regression specimens. Linux admission awaits CI;
Apple and WASI remain unqualified.

### TY03 — analytical typography
[TY03 Powerwave](Design/TY03-Powerwave.md) adds six profiles: spacing, kerning-pairs,
ligatures, numeral-styles, diacritics and feature-proof. Source candidates: 21/25.
The exact-font v4 snapshot contains requested full-run feature settings, face-level
layout tag inventory and measured HarfBuzz output. Native SVG compares every trial
against the first, distinguishes substitution/position/no-observed-difference, and
carries machine-readable per-glyph cluster, advance and offset evidence.
Host qualification: Tools/qualify_ty03.py SANS SERIF NUMERAL_FONT --out NEW_DIRECTORY;
use DejaVu Sans, DejaVu Serif and Carlito. Add --native after swift build. The TY03
CI includes both earlier native regression studies. Platform/runtime integration
is deliberately a separate gate.

## TY04 / TY05 — variable and color specimens

All 25 catalog profiles have source renderer candidates, including variable-axis strips, two-axis matrices, original fvar named instances, and the paginated OpenMoji 17 COLRv0 atlas. See [TY45 contracts, source hashes and asset rights](Design/TY45.md). The host prepares portable v5/v6 snapshots; the Swift renderer never selects OS fonts or substitutes emoji. CI gates native rendering and previous-profile regression.
