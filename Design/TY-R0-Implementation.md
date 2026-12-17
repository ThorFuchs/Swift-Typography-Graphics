# TY-R0 implementation and qualification ledger

## Scope and decisions

The TY-R0 design dossier is preserved as the **target** architecture. The initial
implementation crosses Identity, Repertoire, Comparison and Geometry families
to exercise the provider, data contracts, geometry and layout early. This is
not completion of TY01, TY02 or TY03. Planned profile IDs remain stable.

- 25 profile IDs, six renderers, 19 explicit planned profiles.
- R0 data and property schemas for the six available profiles; 13 schemas including the combined request envelope.
- The six are independent **scalar** proofs. No substitution, GPOS/GSUB, ligature or text-run shaping. R0 family-grid means a common scalar selection at equal em, not arbitrary flowing text.
- The font-under-test is an exact logical reference, SHA-256, collection face index and default variation instance. Resolved snapshots expose the name/style, units per em, hhea ascender/descender, available OS/2 x/cap height, cmap-derived glyph ID, advance, ink bounds and decomposed quadratic/cubic path.
- Path commands are typed; no raw SVG markup from a provider. Requested scalars absent from the inspection list display "Not inspected"; inspected but unmapped scalars display "Unmapped"; empty mapped outlines display "Empty glyph". A geometry request for an unavailable outline throws.
- FontTools is an **offline development helper**, not linked into Swift. It verifies source bytes against a supplied expected SHA-256; it handles default-instance TrueType/CFF outlines and explicitly refuses color fonts. The runtime snapshot provider checks identity and structural limits, not the authenticity of arbitrary snapshot producers. Trust the producer and source lock. No font binaries or derived snapshots bundled.
- R0 SVG labels are plain generic sans-serif and fixed editorial palette placeholders. Shared DTCG/theme resolution, pinned metadata labels, shared scene model, PNG/PDF and complete geometry annotation controls are future work. The sample face is always an actual outline path; its geometry is not restyled by the label palette.
- Runtime semantic validation is not a full JSON Schema validator. The strict JSON entry point checks unknown fields and null objects; external tools can apply the full schema. Typed public requests exercise the same renderer guards.
- Canonical semantic keys/aliases and font admission belong to Swift-Graphics-Design; no new parallel catalogue, alias resolver or system font discovery is introduced.
- Limits: up to 128 rendered cells, 512 inspected scalars per snapshot, 32 snapshots, 100,000 outline segments per snapshot/render, 12,000 px canvas axes, 16–512 px em sizes. Long text and atlas pagination postponed.

## Evidence at source delivery

| Gate | Result |
|---|---|
| Registry and schema generation reproducibility | PASS — 25/25 IDs, six R0 profiles, 13 schemas |
| JSON Schema syntax and requests | PASS — 6 positive and 18 negative examples |
| Actual offline font extraction | PASS — local DejaVu Sans/Serif (test inputs only), exact source hash, UPM, `A` glyph ID/advance/contour, empty space outline |
| Source-hash rejection | PASS |
| Swift test source | Authored — registry, scalars, grid states, determinism, six profiles, failure gates |
| Swift 6.4 compile/test | HOLD — no Swift compiler in authoring environment |
| Rendered SVG golden evidence, actual layout review | HOLD — no executable Swift renderer run yet |
| macOS 15, iOS 18, Linux | HOLD — explicit qualification required |
| WASI | Feasibility gate; FileHandle CLI and provider are separate from portable model |
| Production font resources/shaping/color glyphs | HOLD — require shared admission and qualified provider |

Local extraction witness:
- DejaVu Sans SHA-256 `57f73e11f51999432bf7ab22ce55b6f945d5eca1bf824404cfa9ec2e3718c84e`
- DejaVu Serif SHA-256 `8cb29f7db250ebb2551a6ce2c1e0bfd5a0eb520e9e233370db0493e82e1f36f7`
- Python dependencies fonttools 4.61.1 / jsonschema 4.26.0.
These were available on the authoring host, not claimed members of the production font catalogue or redistribution approvals.

## Next engineering wave TY00/TY01

1. On a Swift 6.4 host, run `swift test`; capture version and all test results.
2. Run `Tools/qualify_r0.py` with two approved test fonts, then `make_study.py` and `render_study.sh` using source hashes from the trusted lock. Inspect all SVGs; qualify bounds, label fitting, missing states, equal-em comparison and actual quadratic/cubic outlines. Add real-font golden witnesses and schema/runtime parity tests.
3. Validate deployment floors and Linux. Add CI using available actual 6.4 runners/images; do not silently lower toolchain.
4. Cooperate with Swift-Graphics-Design on a canonical resolver and resource manifest; admit fonts, face instances and aliases only with source hashes, license/coverage and backend evidence.
5. Establish a portable runtime shaper/outliner interface and candidate backends. Coordinate shared vector scene, label font resolution, DTCG styling, and SVG/raster support. A backend must explicitly qualify variation, color formats, GSUB/GPOS, clusters and missing glyph behavior.
6. Complete TY01 in the frozen 25-profile registry. Then TY02–TY06 according to TY-R0.

No release tag or production qualification implied.
