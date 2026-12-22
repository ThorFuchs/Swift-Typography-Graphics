# Native font provider: handoff for #5

Status: candidate. `NativeFontProvider` (`Sources/TypographyGraphics/NativeFontProvider.swift`)
implements the seam over Swift-Typography's public glyph geometry (CT-T01I,
[Swift-Typography#21](https://github.com/ThorFuchs/Swift-Typography/pull/21)), pinned by revision
until the release train. See [#5](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/5)
and the control tower in Swift-Fonts#7. This note fixes where it plugs in and how it is accepted.

The provider computes on demand, so `FontOutlineProvider` has `snapshot(for:evidence:)` (default:
the complete snapshot). `FontEvidence` names the scalars, the runs to shape and the Unicode
blocks a specimen needs. Sixteen profiles draw natively this way: the scalar and geometry
profiles, default-feature runs (pangram, waterfall, type scale and the comparisons), the Unicode
block and the coverage matrix. Explicit features, axes and colour keep the snapshot path;
`snapshot(for:)` without evidence is refused natively. Latin runs are shaped as English and
Greek runs as Greek; other languages are refused, because Swift-Typography takes no language yet.
References are read as Swift-Fonts selectors (`.familyID` on request), and the SHA-256 and face
index must name a runtime face of that family exactly.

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
