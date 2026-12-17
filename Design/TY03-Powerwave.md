# TY03 — Analytical Typography and OpenType Proofs
17 December 2026 · implementation source candidate; qualification evidence in CI.

## Scope
Preserve 25-profile ontology, add six source-candidate renderers (21/25, 43 schemas,
24 request variants). Accelerate five formerly TY04 analytical profiles into TY03;
canonical phase labels in the original roadmap stay stable. Variation axes and
color emoji are the four remaining profile implementations.
- geometry.spacing: 1–8 distinct scalar glyphs; common em, baseline, advance box,
  signed side bearings, actual ink rectangle, valid empty-glyph status. Not shaped
  run spacing; missing mappings fail.
- geometry.kerning-pairs: 1–6 literal two-scalar samples (no marks or spaces),
  full-run kern=0 versus kern=1. Compare actual shaped advances, glyph sequence,
  offsets and cluster indices; no synthetic tracking.
- shaping.ligatures: 1–6 samples, explicit liga/clig/dlig on/off, three trials
  (disabled, standard, discretionary). Required/default unrelated features remain
  active; a two-letter sequence is not asserted to form a ligature.
- shaping.numeral-styles: one sample, default 0123456789, four combinations of
  lnum/onum and tnum/pnum. Requests are labelled as trials, not guarantees that
  a font provides the style.
- shaping.diacritics: 1–6 samples containing literal combining marks; mark and mkmk
  both off/on, with unrelated defaults intact. HarfBuzz can still compose or
  decompose as part of shaping; exact input UTF-8 is retained in the key. Visible max absolute x/y offset deltas are reported when glyph IDs and clusters match; otherwise no direct offset comparison is asserted.
- shaping.feature-proof: one sample, two to six custom labelled trials, each
  zero to twelve distinct four ASCII alphanumeric feature tags with integer
  values 0–65535. Entire run scope only; unspecified tags remain HarfBuzz default.
  Canonical sorted settings included in shaping identity. Empty settings are
  a genuine default trial, not all features disabled.

## Snapshot evidence
v4 adds face-wide advertised GSUB/GPOS tag inventory and legacy kern-table presence;
explicit feature settings in shaping key and actual HarfBuzz glyph/cluster/advance/
offset stream with real font outlines. Inventory is face-wide, not a per-language
active-feature audit. Legacy kern-table presence is not proof of actual application.
An absent advertised tag or an unchanged trial is not definitive lack of support.
Renderer proves effect relative to first trial: glyph sequence changed / position
changed / no observed difference. Every individual glyph's actual placement and UTF-8
cluster and every trial's feature settings are available as semantic SVG attributes.
No manual substitutions or implicit fallback. Snapshot v1-v3 remain decodable and
feature overrides require v4. Scope horizontal LTR Western/Greek, default variation
instance, no normalization of input strings, bounded request/sample/outline budgets.
Required feature handling/complex script or Unicode normalization are HarfBuzz behavior,
not promises that user overrides can disable all shaping.

## Qualification
Host real DejaVu Sans/Serif and Carlito (CI Debian/Ubuntu packages; exact source
hashes in artifact); seven TY03 requests, including DejaVu numeral no-effect control,
29 shaped trial runs, 21 JSON Schema negative envelopes. Real font source metrics
and HarfBuzz result checks, plus native SVG glyph-by-glyph identity/cluster/position
assertions. Reference kerning AV; office standard ligature; st discretionary ligature;
combining x+dot below+acute with mark offsets; precomposed output from a+acute with
no difference for mark settings. Carlito lining/tabular, lining/proportional,
oldstyle/tabular and oldstyle/proportional; genuine absent/unchanged trial.
TY01 and TY02 regression runs unchanged in scope; artifact includes 7+13+11 SVGs
and font notices. Local host passes are separate from CI native and visual evidence.
No font binary committed.

## Outstanding
Three variation profiles and emoji atlas not implemented. Host-only font preparation
still separate; no shared Graphics Design resource/font resolver/theme, no platform
fallback, no in-process shaper, no Apple/WASI qualification. No release or tag.

Initial CI 50052707597: 15/15 Swift tests, 7 TY03 + 24 earlier native SVGs; 29 trials, 146 positioned glyphs. All seven new graphics visually inspected. All 24 previous SVGs were byte-identical to TY02 evidence. Final visual pass tightens feature headers and exposes mark offset deltas; final CI must requalify.
