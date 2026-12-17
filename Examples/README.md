# R0 study requests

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
