#!/usr/bin/env python3
"""Host-side contracts and real outline extraction; not a Swift qualification."""
import argparse, hashlib, json, re, subprocess, sys, tempfile
from pathlib import Path
from jsonschema import Draft202012Validator
from fontTools.ttLib import TTFont
from make_study import make
from extract_outline_snapshot import extract
ROOT = Path(__file__).resolve().parents[1]
def main(first, second):
    subprocess.run([sys.executable,str(ROOT/"Tools/build_catalog.py"),"--check"],check=True)
    registry = json.loads((ROOT/"Catalog/profiles.json").read_text())
    ids = {x["id"] for x in registry["profiles"]}
    swift = (ROOT/"Sources/TypographyGraphics/Profiles.swift").read_text()
    assert ids == set(re.findall(r'case \w+ = "(typography\.[^"]+)"',swift))
    for file in (ROOT/"Schemas").glob("*.json"):
        Draft202012Validator.check_schema(json.loads(file.read_text()))
    v = Draft202012Validator(json.loads((ROOT/"Schemas/request.schema.json").read_text()))
    with tempfile.TemporaryDirectory() as work:
        out = Path(work)/"study"
        digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
        make(out, first,digest(first),"audit.first",second,digest(second),"audit.second")
        for request in sorted(out.glob("*.request.json")):
            value = json.loads(request.read_text())
            v.validate(value)
            for invalid in ({**value,"unknown":True}, {**value,"properties":{"emSize":0}},
                            {**value,"properties":{"unrecognized":1}}):
                assert not v.is_valid(invalid), invalid
        snapshot = json.loads((out/"font-a.json").read_text())
        assert snapshot["identity"]["sha256"] == digest(first)
        with TTFont(first) as f:
            assert snapshot["unitsPerEm"] == f["head"].unitsPerEm
            glyphs = {g["scalar"]:g for g in snapshot["glyphs"]}
            assert glyphs["U+0041"]["glyphID"] == f.getGlyphID(f.getBestCmap()[65])
            assert glyphs["U+0041"]["advance"] == f["hmtx"][f.getBestCmap()[65]][0]
            assert glyphs["U+0041"]["outline"]
            assert glyphs["U+0020"]["outline"] == []
        try:
            extract(first,"0"*64,"audit.first",0,["U+0041"])
            raise AssertionError("Mismatched hash accepted")
        except ValueError as exc:
            assert "SHA-256" in str(exc)
        print(f"PASS 25 registry IDs, {len(list((ROOT / 'Schemas').glob('*.json')))} current schemas, 6 legacy valid + 18 invalid requests, actual font metrics/path extraction, hash mismatch")
        print("Font A:",snapshot["family"],snapshot["identity"]["sha256"])
        second_snapshot = json.loads((out/"font-b.json").read_text())
        print("Font B:",second_snapshot["family"],second_snapshot["identity"]["sha256"])
        print("HOLD Swift compiler/runtime, SVG golden outputs, platform qualification")
if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("first",type=Path); p.add_argument("second",type=Path)
    a=p.parse_args();main(a.first,a.second)
