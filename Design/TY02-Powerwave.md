# TY02 — Typography Atlas and Geometric Studies
17 December 2026 · implementation source candidate; qualification evidence in CI.

## Scope and catalogue
Keep the frozen 25-profile ontology. TY02 adds four renderers to the eleven TY01/R0 candidates:
- repertoire.unicode-block: complete, deterministic 16-column Unicode block pages with hex
  addresses and separate mapped/empty/missing/reserved/excluded status. Page numbering starts
  at 1; rowsPerPage 1–16 defaults to 8. Every eligible point on the requested page must be
  inspected; unknown or incomplete evidence fails.
- repertoire.coverage-matrix: one or more exact faces × selected curated blocks, complete
  cmap coverage counts/percent and labelled proportion bars, ordered as requested. Single-font
  coverage and multi-font coverage comparison are the same profile.
- geometry.outline-points: native segment-endpoint circles, control-point squares and
  quadratic/cubic control polygons from decomposed font outlines (not designer annotations).
  showHandles defaults true. Endpoint occurrences include reconstructed implicit points;
  do not call these the original glyf point inventory.
- geometry.proportions: 2–8 exact fonts, one independently mapped scalar, shared baseline,
  ink bounds, actual advance and effective em. Normalize by equal-em (default), ink-height,
  cap-height or x-height; metric absent/zero is an explicit error. emSize is the target metric
  height in px for non-equal-em modes, never a hidden tracking/stretch transform.
- Existing glyph-grid accepts exactly one of scalars or a named probe: geometric, status,
  astronomy, inline-math. These are curated symbol groups, not exhaustive emoji, and have
  no platform font fallback.
- Existing glyph-anatomy adds ink width and signed left/right side bearings.

## Frozen Unicode data
Catalog/unicode-repertoire.json and its generated Swift counterpart contain 24 selected
Unicode 15.0.0 blocks, with assigned eligible and nonprinting intervals; 4 explicit probes.
Pinned to Python's UCD 15.0.0 (CPython 3.12) for reproducible generation/check, not the latest
Unicode claim. Curated range definitions are fixed, not full Unicode or complete script
coverage. Greek and Coptic is a Unicode block, not a pure Greek language inventory.
Policy assigned-graphic-v1 excludes Cc, Cf, Cn, Co, Cs, Zl, Zp; includes space and combining
marks. Denominator is the assigned eligible positions, never the number of positions in
a whole block. Reserved/unassigned and nonprinting are reported distinctly in the atlas.
Dingbats retained only as a legacy coverage observation. Unicode scalar cmap coverage
is not sequence support, grapheme rendering, color emoji, shaping or language certification.
No host Unicode categorization is needed during rendering.

## Evidence and contracts
Snapshot v3 adds declared unicodeVersion and complete blockCoverage records (eligible mapped
scalars; glyph ID zero excluded), mutually consistent with any overlapping outline evidence.
Snapshots v1/v2 remain supported. Coverage proofs are explicit caller-supplied evidence from
the exact source bytes, not cryptographic attestation of the producer. No outlines needed
for full-block coverage. Host extracts selected page/probe outlines only; request and snapshot
limits persist. UTF-8/JSON strictness, explicit file digest/face, no platform fallback.

31 schemas, 18 request variants, 15 renderer candidates out of 25. 13 new native SVG study
requests and 11 TY01 regression witnesses. CI compares real DejaVu cmap coverage and
rendered semantic SVG cell states to direct FontTools inventory. Native Swift tests cover
page admission, missing inventory, contradictory snapshots, normalization and actual
control positions. Proof fixtures use installed open fonts; no font binaries committed.

## Outstanding qualification
Unicode version intentionally pinned (future version migration controlled); expand curated
ranges on demand; no arbitrary Unicode range or whole script/language claim. Host Python /
FontTools extraction stays separate from Swift renderer; no central alias/font resource
loader or common theme/token integration yet. Outline studies are monochrome default-instance
proofs; colors/emoji, variable fonts, advanced shaping features, spacing and Apple/WASI
qualification remain open. No release or tag in this wave.
