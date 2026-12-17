# Swift-Typography-Graphics — TY-R0
## Static typographic specimens: architecture and registry proposal
17 December 2026 · Design proposal, not implementation or production qualification.

### Decision
A distinct, read-only graphics engine in the shared graphics ecosystem. It visualizes a font, its glyphs, metrics, character repertoire, behaviour and variation; it is not a font manager, text editor, general page typesetter or font authoring tool. A specimen may accept a bounded sample string, but the substance is the typeface under test. Package target: Swift 6.4; macOS 15, iOS 18, Linux; WASI conditional on the portable font/shaping backend. Graphics Design owns the canonical font resources, licences, semantic references, version locks, design tokens, paints and metadata typography.

The preceding semantic font catalogue is agreed as the naming basis: 61 candidate family keys, 36 baseline-discussion families + 25 wave-2 candidates; nine classes, family names remain aliases, Plex is a superfamily. This is naming agreement, not an admission result for all binaries. The prior catalogue is `Swift-Graphics-Design-Semantic-Font-Catalog.json`; no repository mutation or production admission is implied.

### Three-level taxonomy: engine → family → profile
Canonical profile identifier: `typography.<family>.<profile>`. Family keys describe what is evaluated, not how it is arranged. Layout switches, paper styles, labels, colours, and shape treatments are properties, not additional profiles.

| Profile (prefix typography.) | Required input, beyond common request | Specimen-specific properties / derived output | Phase |
|---|---|---|---|
| identity.font-card | font; optional sample preset | metadata fields, hero glyphs and arrangement | TY01 |
| identity.alphabet | font; character set or preset | case grouping, language, cell spacing | TY01 |
| identity.pangram | font; sample or language preset | lines, case, alignment | TY01 |
| identity.numerals | font; sample or numeric preset | currency/punctuation inclusion, grouping | TY01 |
| repertoire.glyph-grid | font; scalar list or glyph inventory selection | cell labels, order, columns, page size | TY02 |
| repertoire.unicode-block | font; block ID or scalar range; Unicode version | hex axes, status labels, pagination | TY02 |
| repertoire.emoji-atlas | emoji font; pinned sequence set/group | grouping, page size, sequence labels and support status | TY05 |
| repertoire.coverage-matrix | fonts; blocks or probes; pinned Unicode version | metric count/percent, sorting, missing report; denominator policy fixed | TY02 |
| comparison.family-grid | fonts; common sample | layout; equal em, matched cap height or x-height | TY01 |
| comparison.face-grid | family; specific faces or all admitted faces; sample | order by weight/width/slant, grouping | TY01 |
| comparison.superfamily | superfamily reference; common sample | members/order, same normalization | TY01 |
| comparison.waterfall | font; sample; ordered physical sizes or scale | line arrangement, size labels | TY01 |
| comparison.type-scale | ordered role records containing font, size, sample | labels, layout, line-height display; never conflate with same-text waterfall | TY01 |
| geometry.glyph-anatomy | font; one scalar or explicit glyph selection | baseline, cap/x-height, ascender/descender, ink box, advance, verified anatomy annotations | TY03 |
| geometry.outline-points | font; one glyph | curves, vertices, handles, optional tangent diagnostics; actual outline | TY03 |
| geometry.proportions | fonts; glyph/sample anchors | equal-em or matched-height normalization, measured/source metric labels | TY03 |
| geometry.spacing | font; glyphs or short string | advances, bearings, ink bounds, positions | TY03 |
| geometry.kerning-pairs | font; list of pairs | kern on/off, shaped advances and delta | TY04 |
| shaping.ligatures | font; list of sample sequences | supported feature toggles, resulting glyph runs | TY04 |
| shaping.numeral-styles | font; numeric samples | requested pnum/tnum/lnum/onum features and actual effect | TY04 |
| shaping.diacritics | font; base/mark sequences | normalization explicit, glyph positioning proof | TY04 |
| shaping.feature-proof | font; samples and feature settings | compare requested tags/values, actual applied results | TY04 |
| variation.axis-strip | variable face; axis and sampled values; sample | sample order, labels, shared normalization | TY04 |
| variation.axis-matrix | variable face; two distinct axes and sampled values; sample | x/y axis assignment, cells, fixed other coordinates | TY04 |
| variation.named-instances | variable face; sample; instance set optional | metadata, order and grouping; no invented instances | TY04 |

25 profiles: 4 identity, 4 repertoire, 5 comparison, 5 geometry, 4 shaping, 3 variation. TY00 is shared analysis resource and capability spike; TY06 qualifies all profiles and platform render routes. Phases provide implementation sequence, not a release commitment.

### Fundamental data contract
Each profile owns a versioned JSON Schema for data and one for profile properties; shared $defs belong to a common schema module. These are conceptual shapes, not published final JSON Schemas.
- FontRef: a registered canonical semantic key or accepted family alias; explicit face ID or exact selection (weight/width/slant), optional variable instance/axis settings. Resolve to pinned asset SHA-256 + collection face index + coordinates. No silent synthesized bold/italic.
- Sample: tagged UTF-8 bounded text or tagged versioned preset; language, direction, normalization, OpenType shaping features where applicable. Standard presets include mixed case, alphabet Western Latin, modern Greek, English/German pangram, numerals, monetary/units, chart labels, diacritics, inline symbols and selected mathematical operators. Defaults declared and versioned, text length bounded.
- GlyphSelection: scalar, glyph ID/name (valid for one exact binary/face), or a shaped sequence contract with explicit single-glyph requirement for outline profiles. A Unicode scalar is not a glyph and a glyph ID is not a portable Unicode identifier.
- CharacterSet: explicit Unicode scalar list/range, Unicode block ID, semantic probe set or inventory selection. Pin Unicode release and assigned-character inclusion policy; separate Unicode codepoint mode from glyph ID order.
- EmojiSequenceSet: pinned Unicode Emoji/RGI group/version, ordered sequences and presentation intent. Sequence rendering qualification separate from scalar coverage and colour-format support.
- ComparisonSelection: ordered faces, family/superfamily, common sample. A fixed em-size comparison preserves real relative type proportions; equal x-height or cap-height normalization is explicit and must label measured values.
- SizeSeries: explicit unitful sizes (or resolved design-token scale); TypeRoleSeries: role, font, size, optional line-height and sample; AxisSeries: axis tag, ordered in-range values or named instances, other coordinates explicit/defaulted. Treat numerical data defining the evaluated comparison as data, not style; layout and overlays as properties.

Example: glyph anatomy
```json
{
  "profile": "typography.geometry.glyph-anatomy",
  "data": {
    "font": {"ref": "serif.classical", "weight": 400},
    "glyph": {"kind": "scalar", "value": "U+0067"}
  },
  "properties": {
    "guides": ["baseline", "x-height", "descender", "advance", "ink-bounds"],
    "labelUnits": "font-units",
    "showCodepoint": true
  },
  "theme": "editorial.light"
}
```
Illustrative only: exact shared envelope/style reference negotiated with Swift-Graphics-Design.

Example: variable axis matrix
```json
{
  "profile": "typography.variation.axis-matrix",
  "data": {
    "font": {"ref": "sans.technical"},
    "sample": {"kind": "text", "value": "Aa 0123"},
    "x": {"tag": "wdth", "values": [75, 87.5, 100]},
    "y": {"tag": "wght", "values": [100, 400, 700]}
  },
  "properties": {"showAxisValues": true, "normalize": "em"}
}
```
Axes illustrated from the audited IBM Plex Sans variable file; runtime admission and range validation mandatory.

### Font data and portability
- Read OpenType font identity/face indices, cmap (including variation mappings), glyph outlines (glyf/loca or CFF/CFF2), metrics (head, hhea, hmtx, OS/2), fvar/STAT/avar and applicable variation metrics; layout shaping GSUB/GPOS/GDEF via a qualified engine. MATH provides math capabilities but formula composition belongs to the Math Engine.
- Keep font metrics, actual ink bounds, and advance box distinct. Exact x-height and cap-height metadata when available; measured x/H proxies identified honestly, unavailable otherwise. Declared typographic ascender/descender and clipping bounds are different metrics. Geometry is in font units; y-up converted to the graphics coordinate system once.
- TrueType quadratic and CFF cubic Béziers: show actual points and handles, separately distinguish implicit points if reconstructed. Designer's letters need not obey perfect circles. Stated anatomical labels and construction circles require explicit verified annotations or clearly labelled geometric fitting, never inferred as historical design intent.
- Shaping a sample is not scalar cmap lookup. A mapped scalar does not prove correct mark attachment/ligature/sequence support. Missing, unsupported format, unassigned, nonprinting, and valid empty glyph need distinct states; .notdef cannot be silently replaced by another face. For emoji test RGI sequences and supported colour render tier independently, OpenMoji resource with attribution/licence. No platform font fallback unless explicitly requested as a separate non-reproducible mode outside admission.
- Font-under-test cannot be restyled by the general theme. Shared design tokens govern title, metadata, guides, backgrounds, status colours, patterns, labels and axes. The evaluated face, size, coordinates, OpenType settings and glyph geometry are data. Rough style might decorate auxiliary guides, never distort glyph contours or diagnostic positions.
- Static vector scene, SVG and raster output; PDF through qualified shared renderer. Prefer outline paths and explicit colour-glyph layer render for portability. Do not equate byte-identical raster output across system rasterizers. Use shared portable font parser + shaper/outliner interface with pinned backend, qualification by reference outputs; WASI capability gate.

### Qualifications and resource boundaries
1. Profile registry completeness 25/25, valid/invalid JSON fixtures for both data/properties and canonical reference resolution. Explicit errors for unknown/unadmitted fonts, unsupported axes, tags, non-scalar codepoints, invalid face/glyph IDs, oversize matrices.
2. Actual pinned source fonts; file hash and face evidence; check family aliases and no implicit platform fallback. No need to duplicate the font bundle in this engine.
3. Independent measurements from FontTools plus reference shaping: cmap, glyph bounds, unitsPerEm, advances and kerning; variation instances; compare outlines/coordinates at tolerances, no fake glyphs.
4. Glyph atlas: assigned/mapped and printable denominator reported; 100% font-block coverage not conflated with language support. Include reserved/empty/missing states. Coverage source algorithm/test version recorded.
5. Static scene/golden checks: no overlaps/clipping, labels correct, comparable normalization and scale, pagination deterministic, missing colours accessible. Width/height and glyph count budgets; long atlas rendered in bounded pages rather than silently truncated.
6. macOS, iOS and Linux qualification; WASI separate feasibility/qualification gate. Capabilities report mono outlines, colour formats, feature shaping, variable axes, etc. Explicit partial support is allowed; do not pretend all profiles supported on all backends.

### Study artefact
The accompanying six-panel PNG uses existing locally available font binaries from the audit, real Pillow/FreeType text rendering (with selected variable weight coordinates), real EB Garamond outline extracted with FontTools and rendered to an image, Unicode cmap samples from STIX Two Math and coverage cells from the earlier audit. It is an exploratory layout prototype, not native Swift output or proof of cross-platform rendering. Only direct scalar coverage represented, no shaping qualification is implied. Raster font specimens should preserve applicable notices if redistributed with fonts; no font binary is embedded in the PNG.

### Reference sources
- Adobe Typekit Practice, Getting the most out of type specimens: https://practice.typekit.com/lesson/getting-the-most-out-of-type-specimens/
- TypeType, TT Commons family specimen: https://typetype.ru/wp-content/uploads/tt_commons_specimen.pdf
- Fontwerk, CASE family specimen: https://fontwerk.com/media/pages/fonts/case-collection/c476acedb7-1785830684/fontwerk-case-collection-specimen.pdf
- OpenType font file: https://learn.microsoft.com/typography/opentype/spec/otff
- OpenType cmap: https://learn.microsoft.com/typography/opentype/spec/cmap
- OpenType OS/2: https://learn.microsoft.com/typography/opentype/spec/os2
- OpenType variable fonts: https://learn.microsoft.com/en-us/typography/opentype/spec/otvaroverview
- OpenType fvar: https://learn.microsoft.com/en-us/typography/opentype/spec/fvar
- Unicode UTS #51: https://www.unicode.org/reports/tr51/
