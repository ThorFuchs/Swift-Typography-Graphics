# Shared gallery requests

These four inputs exercise two independent choices. Each is a native `SpecimenRequest` for the existing JSON decoder, in a `.typography.json` file that the `TypographyDiagrams` registration claims ([#6](https://github.com/ThorFuchs/Swift-Typography-Graphics/issues/6)).

| Face | Glyph anatomy | Glyph grid |
| --- | --- | --- |
| Source Sans 3 Regular | [g](source-sans-3-anatomy.typography.json) | [Latin, Greek and digits](source-sans-3-grid.typography.json) |
| Cascadia Mono Regular | [g](cascadia-mono-anatomy.typography.json) | [Latin, Greek and digits](cascadia-mono-grid.typography.json) |

[Typography Gallery](https://github.com/ThorFuchs/Swift-Typography/issues/10) starts on a row. [Diagram Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery/issues/5) starts on a column. Moving between rows changes only `data.font`. Preserve the selection and valid properties when navigating. The grid retains the anatomy character. Submit the same cell through [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams/issues/16) and compare the decoded request, exact identity and rendered output under the same backend.

The profile selects the projection. Data identifies the face and Unicode scalars. Properties control each specimen. Host style is separate and uses the existing default here. The strict TY05 schema rejects a new top-level style key. The 25 existing profiles include other input shapes such as shaped text or multiple faces.

## Reproduce with the existing tools

The source is [Swift-Fonts at d7ea8b1](https://github.com/ThorFuchs/Swift-Fonts/tree/d7ea8b18820b9f7ec47a8f9b4ada144568e5847a/Sources/Fonts/Resources/Fonts). The regular OTF paths below match the [engine test identities](https://github.com/ThorFuchs/Swift-Typography/blob/94bf17f362ba1028df25516fda35f60582a109a2/Tests/TypographyTests/StaticTextShapingTests.swift). Selectors are examples from the [working catalogue](https://github.com/ThorFuchs/Swift-Fonts/blob/efafb9e8180d6d8d6eec5539967d92d0aa16967c/Catalog/FontCatalog-R1.json). No font files or derived snapshots are stored here.

From the repo root, after installing the host dependencies listed in the package README, run the following with a local Swift-Fonts checkout. Use a fresh output directory for each run.

```sh
export FONT_ROOT="$PWD/../Swift-Fonts/Sources/Fonts/Resources/Fonts"
python3 Tools/check_gallery_examples.py
python3 Tools/check_gallery_examples.py --render "$FONT_ROOT" --out /tmp/typography-gallery-study
```

The first command validates JSON Schema and the two-axis invariants. The second hands each verified input to the existing preparation and native rendering pipeline. This tests the specimen renderer independently of app wiring.

Then submit the same cells through the DiagramKit registry. The test compares each decoded request, face identity and SVG with the study and writes the SVG, the PDF on Apple platforms and `summary.json` (faces, glyph IDs, scalar mapping, bounds, page size):

```sh
TYPOGRAPHY_GALLERY_STUDY=/tmp/typography-gallery-study TYPOGRAPHY_GALLERY_OUT=/tmp/typography-gallery-out \
  swift test --filter GalleryQualificationTests
python3 Tools/compare_gallery_hosts.py LINUX_OUT APPLE_OUT --pdf APPLE_OUT
```

The `DiagramKit adapter` workflow runs both hosts on the same snapshots and compares them.
