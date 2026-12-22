# Example catalogue

Original specimen requests for the `typography` language: one folder per specimen type and a manifest that describes them. The gallery app of [Swift-Diagram-Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine) (`Apps/DiagramGallery`) copies this folder.

Every type starts with one example per tier (`simple`, `advanced`, `showcase`). After these it can list any number of variations: entries without a `tier`, whose title names the form first.

## What is covered

Fifteen of the 25 profiles, all drawn by `NativeFontProvider` with the faces Swift-Fonts bundles by default (Source Sans 3 and Cascadia Mono): font card, alphabet, numerals, glyph grid, family grid, glyph anatomy, pangram, waterfall, face grid, type scale, outline points, proportions, spacing, Unicode block and coverage matrix.

What is left out, and why:

- **Superfamily** draws natively too, but the bundled faces hold no superfamily. An example needs a host that links more font packs.
- **Kerning pairs, ligatures, numeral styles, diacritics, feature proof** need explicit OpenType features and a list of the face's features.
- **Axis strip, axis matrix, named instances** need variable faces at chosen coordinates.
- **Emoji atlas** needs colour layers.

The last nine still need prepared snapshots until Swift-Typography offers this data. See [Design/TY-Native-Provider.md](../../Design/TY-Native-Provider.md).

Native text runs are shaped as English (`Latn`) or Greek (`Grek`). Other languages, and characters outside Swift-Typography's Latin runs such as `€` and `≠`, are refused.

## Adding an example

Name the file `<type>/<tier>-<slug>.typography.json` or `<type>/variation-<slug>.typography.json` and list it in `catalog.json` with a title, a summary, 2 to 6 features and the drawing's `size` in points. A request names the exact face by selector, SHA-256 and face index. `swift test --filter CatalogTests` draws every example and compares its size. `Tools/render_catalog_reference.py` draws the same requests from FontTools and HarfBuzz snapshots; CI requires both drawings to be identical on Linux and macOS.
