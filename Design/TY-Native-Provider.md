# Native font provider: handoff for #5

Status: preparation only. No native provider is implemented here until Swift-Typography exports
an agreed public API that passes Apple and Linux qualification (see
[#5](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/5) and the control tower in
Swift-Fonts#7). This note fixes where it plugs in and how it is accepted.

## Seam

The DiagramKit adapter (`TypographyDiagrams`, #6) already takes any `FontOutlineProvider`:

```swift
TypographyDiagramOptions(provider: nativeProvider, providerVersion: "swift-typography.<revision>")
```

`providerVersion` names the evidence. It is the descriptor's `upstreamVersion` and part of the
artwork's `engineVersion`, so hosts' caches change with the provider. The renderer, the scene
reader and the PDF stay as they are.

The provider returns `FontSnapshot` values. That keeps the versioned snapshot interchange and
lets Python/FontTools/HarfBuzz stay an independent witness.

## Mapping from the native representation

| Native (Typography D1) | Snapshot (`FontSnapshot`, `ShapedRun`) |
| --- | --- |
| Swift-Fonts face identity and glyph IDs | `identity` (ref, SHA-256, face index) and `glyphID`, exact |
| Physical points for a nominated em | Font design units; convert once with `unitsPerEm` |
| Absolute glyph positions | Relative advances and offsets; no invented clusters |
| UTF-16 ranges | UTF-8 cluster offsets at scalar boundaries |
| Unpainted geometry, y up | Outline commands in font units, y up; the renderer scales and flips once |

Never scale or flip twice: `SVGRenderer` applies `translate(x y) scale(s -s)` to font units.

## Acceptance

1. Same two faces and two profiles as the shared gallery (`Examples/Galleries`): run
   `GalleryQualificationTests` once with snapshots and once with the native provider, and compare
   the two `summary.json` and SVG sets with `Tools/compare_gallery_hosts.py --any-provider`. Glyph IDs, scalar
   mapping, bounds and page sizes must match; any difference is a finding, not a tolerance.
2. Static Latin and Greek, whitespace, ligatures and combining marks, and mismatch failures
   (wrong SHA-256, missing face, unmapped scalar) as in issue #5.
3. Contour winding and ink bounds against the FontTools snapshot.
4. Keep the snapshot paths for axes, features and colour until the native provider covers them.
