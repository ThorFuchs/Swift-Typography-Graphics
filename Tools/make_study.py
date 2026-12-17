#!/usr/bin/env python3
"""Prepare a six-specimen local study from two explicitly hash-pinned font files."""
import argparse, json
from pathlib import Path
from extract_outline_snapshot import extract

def write(path, value):
    with path.open("x", encoding="utf-8") as f:
        json.dump(value, f, indent=2, ensure_ascii=False, allow_nan=False)
        f.write("\n")

def make(out, first, first_sha, first_ref, second, second_sha, second_ref):
    out.mkdir(parents=True, exist_ok=False)
    latin = [f"U+{cp:04X}" for cp in [*range(65,91), *range(97,123), *range(48,58)]]
    extra = ["U+0020","U+00E9","U+03A9","U+2192","U+25A0","U+1F984"]
    first_data = extract(first, first_sha, first_ref, 0, latin + extra)
    second_data = extract(second, second_sha, second_ref, 0, ["U+0041","U+0061","U+0047","U+0067"])
    ref, other = first_data["identity"], second_data["identity"]
    write(out / "font-a.json", first_data)
    write(out / "font-b.json", second_data)
    profiles = [
        ("font-card","identity.font-card",{"font":ref},{"emSize":112,"columns":4}),
        ("alphabet","identity.alphabet",{"font":ref},{"emSize":64,"columns":13}),
        ("numerals","identity.numerals",{"font":ref},{"emSize":76,"columns":10}),
        ("glyph-grid","repertoire.glyph-grid",{"font":ref,"scalars":extra},{"emSize":72,"columns":6}),
        ("family-grid","comparison.family-grid",{"fonts":[ref,other],"scalars":["U+0041","U+0061","U+0047","U+0067"]},{"emSize":92}),
        ("glyph-anatomy","geometry.glyph-anatomy",{"font":ref,"glyph":"U+0067"},{"emSize":380})
    ]
    for name, profile, data, props in profiles:
        write(out / (name + ".request.json"), {"profile":"typography."+profile,"data":data,"properties":props})
    print(f"Prepared {len(profiles)} requests; source hashes verified. No font files copied.")

if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out",type=Path,required=True)
    for n in ("first","second"):
        p.add_argument("--"+n,type=Path,required=True)
        p.add_argument("--"+n+"-sha",required=True)
        p.add_argument("--"+n+"-ref",required=True)
    a=p.parse_args()
    make(a.out,a.first,a.first_sha,a.first_ref,a.second,a.second_sha,a.second_ref)
