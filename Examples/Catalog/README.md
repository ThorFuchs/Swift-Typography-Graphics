# Example catalogue

Original specimen requests for the `typography` language: one folder per specimen type and a manifest that describes them. The gallery app of [Swift-Diagram-Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine) (`Apps/DiagramGallery`) copies this folder.

Every type starts with one example per tier (`simple`, `advanced`, `showcase`). After these it can list any number of variations: entries without a `tier`, whose title names the form first.

## What is covered

The six profiles that draw with `NativeFontProvider` and the faces Swift-Fonts bundles by default (Source Sans 3 and Cascadia Mono): font card, alphabet, numerals, glyph grid, family grid and glyph anatomy.

The other 19 profiles (waterfall, type scale, kerning pairs, ligatures, axes, emoji and so on) need shaped runs, axes, block inventories or colour. Those exist only as prepared font snapshots, which are not stored in this repository, so a host with the native provider can't draw them yet. See [Design/TY-Native-Provider.md](../../Design/TY-Native-Provider.md).

## Adding an example

Name the file `<type>/<tier>-<slug>.typography.json` or `<type>/variation-<slug>.typography.json` and list it in `catalog.json` with a title, a summary, 2 to 6 features and the drawing's `size` in points. A request names the exact face by selector, SHA-256 and face index. `swift test --filter CatalogTests` draws every example and compares its size.
