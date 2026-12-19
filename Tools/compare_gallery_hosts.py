"""Compare the shared gallery output of two hosts on the same font evidence.

Each directory is a TYPOGRAPHY_GALLERY_OUT of GalleryQualificationTests: one SVG per cell and
summary.json (profile, exact faces, provider version, page size, glyph IDs, scalar mapping and
bounds). Both must match exactly. A directory given with --pdf must also hold one PDF per cell (the test checks its single page).
"""
import argparse
import json
from pathlib import Path


def cells(directory):
    summary = json.loads((directory / "summary.json").read_text())
    if len(summary) != 4:
        raise SystemExit(f"{directory}: expected four gallery cells, found {len(summary)}")
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("other", type=Path)
    parser.add_argument("--pdf", type=Path, action="append", default=[], help="a directory that must hold PDFs")
    parser.add_argument("--any-provider", action="store_true",
                        help="compare two providers of the same faces (for example snapshots and native)")
    args = parser.parse_args()
    reference, other = cells(args.reference), cells(args.other)
    if args.any_provider:
        for summary in (reference, other):
            for cell in summary.values():
                cell.pop("providerVersion")
    if reference != other:
        for name in sorted(set(reference) | set(other)):
            if reference.get(name) != other.get(name):
                print(f"summary differs for {name}:\n  {reference.get(name)}\n  {other.get(name)}")
        raise SystemExit("summary.json differs between hosts")
    for name, cell in sorted(reference.items()):
        a = (args.reference / f"{name}.svg").read_bytes()
        b = (args.other / f"{name}.svg").read_bytes()
        if a != b or len(a) != cell["svgBytes"]:
            raise SystemExit(f"{name}.svg differs between hosts")
        for directory in args.pdf:
            pdf = (directory / f"{name}.pdf").read_bytes()
            if not pdf.startswith(b"%PDF-"):
                raise SystemExit(f"{directory}/{name}.pdf is not a PDF")
        faces = ", ".join(f"{f['ref']}@{f['sha256'][:12]}" for f in cell["faces"])
        glyphs = " ".join(f"{g['scalar']}→{g['glyphID']}" for g in cell["glyphs"])
        print(f"{name}: {cell['profile']} {faces} {cell['width']}×{cell['height']} pt, {len(a)} SVG bytes, {glyphs}")
    print(f"{len(reference)} cells identical across hosts")


if __name__ == "__main__":
    main()
