# R0 study requests

The [example catalogue](Catalog/README.md) holds 28 requests that draw with the native font provider, sorted by specimen type.

See the [shared gallery requests](Galleries/README.md) for a two-face, two-profile study with pinned identities.

Generate six concrete examples with `Tools/make_study.py` using two pinned actual fonts. This avoids publishing fake glyphs or third-party font snapshots.

The geometry request is a single Unicode scalar and exact face. Replace the illustrative digest with the trusted source lock hash (the sample itself is not a real admitted font):

```json
{
  "profile": "typography.geometry.glyph-anatomy",
  "data": {
    "font": {
      "ref": "serif.classical",
      "sha256": "0000000000000000000000000000000000000000000000000000000000000000",
      "faceIndex": 0
    },
    "glyph": "U+0067"
  },
  "properties": {
    "emSize": 380,
    "showCodepoints": true
  }
}
```

The `identity.alphabet`, `identity.numerals` and `identity.font-card` profiles have preset scalar lists, overridable via `data.scalars`. The glyph-grid requires an explicit list. Family-grid takes two to eight exact references as `data.fonts`, and one to sixteen distinct scalars. The current schema intentionally has no variation or shaping parameters; see the target design for those extensions.

Render one request:

```sh
swift run typography-atlas /tmp/ty-study/glyph-anatomy.request.json \
  /tmp/ty-study/glyph-anatomy.svg /tmp/ty-study/font-a.json
```

The CLI refuses to overwrite an existing output.

## TY01 shaped specimen

Waterfall takes a text/preset sample and a strictly increasing array of
physical px sizes. Use the same exact font identity and file manifest across
preparation and rendering. The source digest below is illustrative only.

```json
{
  "profile": "typography.comparison.waterfall",
  "data": {
    "font": {
      "ref": "sans.default",
      "sha256": "0000000000000000000000000000000000000000000000000000000000000000",
      "faceIndex": 0
    },
    "sample": {"kind": "text", "value": "Quick brown fox"},
    "sizes": [20, 28, 40, 52, 68, 88]
  },
  "properties": {}
}
```

In this wave, exact face selection via SHA-256 + collection face index is
mandatory. The shared semantic resolver is a later integration. The
`sample` tagged union supports the eight presets in
`Catalog/sample-presets.json` or custom bounded text; optional language/script
override defaults. No implicit normalization or fallback.
