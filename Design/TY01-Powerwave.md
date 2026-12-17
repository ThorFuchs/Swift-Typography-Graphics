# TY01 Powerwave — identity and comparison

**Source candidate, 17 December 2026.** This implementation wave realizes all
nine Identity and Comparison profiles as bounded monochrome specimens, while
preserving the R0 glyph-grid and anatomy renderers. It does not claim release
or platform qualification, full advanced typography, or shared font admission.

## Implemented surface

| Canonical profile | Modes and R1 semantics |
|---|---|
| typography.identity.font-card | Scalar hero glyphs or explicitly shaped sample |
| typography.identity.alphabet | Latin uppercase/lowercase preset or explicit scalar list |
| typography.identity.pangram | Default English pangram, German preset or bounded LTR sample |
| typography.identity.numerals | Digit preset or explicit scalar list |
| typography.comparison.family-grid | Shared scalar set or same positioned text at equal physical em |
| typography.comparison.face-grid | Exact face list, common font family metadata, shared shaped sample |
| typography.comparison.superfamily | Caller-attested group label, explicit members, equal em |
| typography.comparison.waterfall | Same positioned sample at strictly ascending physical px sizes |
| typography.comparison.type-scale | Ordered distinct role records; independent faces, sizes, line heights and shaped samples |
| typography.repertoire.glyph-grid | R0 explicit scalar inventory with unmapped/uninspected/empty states |
| typography.geometry.glyph-anatomy | R0 ink bounds, baseline, available font metrics and actual advance |

25 profile IDs remain stable. 11 renderer candidates; 14 planned profiles.
23 schemas cover the 11 data and property contracts plus request envelope
(13 variants because two profiles retain scalar and shaped modes).
Eight versioned sample presets. A declared superfamily group is not an
admitted registry relation until Swift-Graphics-Design integration.

## Implementation boundary

The Swift renderer composes **actual glyph outlines and glyph positions**
and never performs a scalar-to-glyph substitution for a shaped sample.
The host-only HarfBuzz C ABI adapter shapes the exact verified font bytes:
horizontal LTR, explicitly specified Latn/Grek script and language, default
features and default variation instance. Cluster offsets are UTF-8 bytes.
FontTools extracts monochrome outlines of resulting glyph IDs, including
ligature glyphs that do not directly map from individual scalars. Missing
glyph ID zero, unsupported color outlines, open contour or source hash
mismatch fail closed. No fallback and no implicit normalization. No paragraph
bidi, mixed-script shaping guarantees, emoji, variable coordinates or
arbitrary OpenType features.

Snapshot v2 adds shaped runs keyed by exact UTF-8 text, script and language,
backend version and positioned glyphs. R0 snapshot v1 remains accepted for
scalar profiles. Each positioned glyph carries its advance, offsets, actual
ink bounds and typed contour commands. Swift validates finite coordinates,
horizontal advance, cluster boundaries, exact identity and bounded commands;
an absent shaped run fails rather than falling back to direct cmap lookup.
The provider contract remains replaceable with a native runtime shaper.
The host extractor is not an in-process Swift font loader; snapshots are
trusted provider output, not signed attestations.

Rows include actual ink and advance extents, negative bearings, glyph
position offsets and vertical font metrics. Waterfall never shrinks the
requested physical em size; an oversized canvas fails. Type scale respects
requested role order, independent fonts, size and optional line-height;
line-height smaller than required ink extents is expanded for the proof.
Metadata labels are bounded editorial placeholders using generic sans-serif.
Visual and accessibility review, shared style/token resolver, native font
loader, raster/PDF export and full layout qualification remain gates.

## Verification ledger

Host authoring run using the locally available DejaVu Sans, Sans Bold and
Serif font files as test inputs (no binaries or derived snapshots committed):

- **PASS** 25 registry IDs, 11 implementation candidates, 23 meta-validated
  schemas; 11 generated requests and 33 rejected invalid variants.
- **PASS** six R0 request variants still accepted; 18 R0 negative fixtures rejected.
- **PASS** actual HarfBuzz 10.2.0 / FontTools 4.61.1 shaping, exact SHA-256
  identities and glyph extraction. DejaVu Sans: `office` 6 scalars → 4
  positioned glyphs; `AV` raw advances 2802 → 2671 font units with shaping;
  decomposed e + combining acute produces one glyph; Greek cluster and
  nonzero glyph IDs confirmed.
- **PASS** single-request path prepared all 11 exact font snapshot bundles
  from an explicit file manifest (no platform font lookup).
- **PASS** Python syntax and shell syntax; registry generation matches.
- **HOLD** local Swift compiler absent. Swift test source includes all 11
  profiles, ligature-position witness using synthetic data, invalid order,
  missing run, face-family mismatch, exact UTF-8 distinction.
- **PENDING** remote Linux workflow uses the official Swift 6.4.3 Noble
  container and invokes Swift tests plus all 11 native SVG renderers. Parse
  SVG, assert canvas limits/path presence, publish only SVG and qualification
  metadata (not font bytes/snapshots) with font notices. A green run is
  evidence of execution, not visual/pixel-perfect or cross-platform admission.
- **HOLD** Apple floors, Linux platform release, WASI, catalog resource admission,
  real-font visual review and shared design token mapping.

## User-facing workflow

See README for one request + one explicit font file manifest, or build the
full study with three pinned test files. All snapshots are intermediate
proof material in the output directory. Original fonts are not copied.

## Remote qualification and visual review

Linux x86_64 Swift 6.4.3 run [50045692283](https://github.com/ThorFuchs/Swift-Typography-Graphics/actions/runs/50045692283)
at commit `2d655b7cb654143e493716cf393db1ad62b4c137`:
- 8/8 Swift tests passed, zero failures.
- HarfBuzz 8.3.0 / FontTools 4.61.1 generated the 11/11 real-font native SVG
  witnesses; 23 schemas, 11 valid and 33 invalid requests, matching ligature
  and kerning measurements. Artifact 17111511179 SHA-256
  `918df8e676e041c2db76ea373e96a1087dd50c061d61ea41b0b218db6aab0bb6`.
- Download verified against the artifact digest. All 11 SVGs rasterized for
  visual inspection. Found duplicate waterfall size labels and a truncated
  anatomy codepoint in a bounded title; visual repair uses compact
  waterfall rows with one size label, and an independent scalar metadata
  label. Regression test assertions added; requalify the repaired commit.
- No Apple/WASI or pixel-identical cross-renderer qualification implied.
