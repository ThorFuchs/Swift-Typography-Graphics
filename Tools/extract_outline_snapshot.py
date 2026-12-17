#!/usr/bin/env python3
"""Offline proof extraction; no font downloading, installation, or runtime dependency.
Requires fontTools. Exact input hash is mandatory. Default variable instance only.
"""
import argparse
import hashlib
import io
import json
import re
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools import __version__ as fonttools_version
from shape_runs import HarfBuzz, resolve
from fontTools.pens.basePen import BasePen
from fontTools.pens.boundsPen import BoundsPen

class OutlinePen(BasePen):
    def __init__(self, glyphset):
        super().__init__(glyphset)
        self.commands = []

    def add(self, kind, *points):
        self.commands.append({"kind": kind, "points": [{"x": float(x), "y": float(y)} for x, y in points]})

    def _moveTo(self, p): self.add("move", p)
    def _lineTo(self, p): self.add("line", p)
    def _qCurveToOne(self, p, q): self.add("quadratic", p, q)
    def _curveToOne(self, p, q, r): self.add("cubic", p, q, r)
    def _closePath(self): self.add("close")
    def _endPath(self): raise ValueError("Open contours are not supported in R0")

def codepoint(s):
    if not re.fullmatch(r"U\+[0-9A-F]{4,6}", s): raise ValueError(f"Invalid scalar {s}")
    n = int(s[2:], 16)
    if n > 0x10ffff or 0xd800 <= n <= 0xdfff or f"U+{n:04X}" != s: raise ValueError(f"Invalid scalar {s}")
    return n

def extract(path, digest, ref, face, scalars, samples=(), blocks=()):
    if not re.fullmatch("[0-9a-f]{64}", digest): raise ValueError("Expected lowercase SHA-256")
    if len(ref.encode()) not in range(1, 121) or not 0 <= face <= 65535: raise ValueError("Invalid identity")
    if not 0 <= len(scalars) <= 512 or len(set(scalars)) != len(scalars): raise ValueError("Invalid scalar list")
    if path.stat().st_size > 64_000_000: raise ValueError("Font exceeds 64 MB")
    blob = path.read_bytes()
    if len(blob) > 64_000_000 or hashlib.sha256(blob).hexdigest() != digest: raise ValueError("Font SHA-256 mismatch or size limit")
    with TTFont(io.BytesIO(blob), fontNumber=face) as font:
        # Reject non-collection face selections (TTFont can otherwise ignore an index).
        is_collection = blob[:4] == b"ttcf"
        if not is_collection and face != 0: raise ValueError("Non-collection face index must be zero")
        if not ("glyf" in font or "CFF " in font or "CFF2" in font):
            raise ValueError("Monochrome outlines unavailable")
        if any(tag in font for tag in ("COLR", "CBDT", "sbix", "SVG ")):
            raise ValueError("Color fonts are deferred; no silent monochrome substitution")
        gs = font.getGlyphSet()
        cmap = font.getBestCmap() or {}
        glyphs = []
        total = 0
        for scalar in scalars:
            cp = codepoint(scalar)
            name = cmap.get(cp)
            if name is None or font.getGlyphID(name) == 0: continue
            g = gs[name]
            pen = OutlinePen(gs)
            g.draw(pen)
            bp = BoundsPen(gs)
            g.draw(bp)
            bounds = None if bp.bounds is None else dict(zip(("minX","minY","maxX","maxY"), map(float, bp.bounds)))
            total += len(pen.commands)
            if len(pen.commands) > 8192 or total > 100_000: raise ValueError("Outline budget exceeded")
            glyphs.append({"scalar": scalar, "glyphID": font.getGlyphID(name), "advance": float(g.width),
                           "bounds": bounds, "outline": pen.commands})
        runs = []
        if samples:
            if len(samples) > 32: raise ValueError("Too many shaping samples")
            hb = HarfBuzz()
            order = font.getGlyphOrder()
            for sample in samples:
                key = resolve(sample)
                if any(run["key"] == key for run in runs): continue
                positioned = hb.shape(blob, face, font["head"].unitsPerEm, key)
                for positioned_glyph in positioned:
                    g = gs[order[positioned_glyph["glyphID"]]]
                    pen, bp = OutlinePen(gs), BoundsPen(gs)
                    g.draw(pen); g.draw(bp)
                    bounds = None if bp.bounds is None else dict(zip(("minX","minY","maxX","maxY"),map(float,bp.bounds)))
                    total += len(pen.commands)
                    if len(pen.commands) > 8192 or total > 100_000: raise ValueError("Shaped outline budget exceeded")
                    positioned_glyph.update(bounds=bounds, outline=pen.commands)
                runs.append({"key":key,"backend":f"HarfBuzz {hb.version} / FontTools {fonttools_version}",
                             "glyphs":positioned})
        os2 = font.get("OS/2")
        # R0 uses one explicit source for all vertical metrics (hhea); no inferred x/H measurements.
        hhea = font["hhea"]
        data = {"version": 1, "identity": {"ref": ref, "sha256": digest, "faceIndex": face},
                "family": font["name"].getBestFamilyName() or font["name"].getDebugName(1),
                "style": font["name"].getBestSubFamilyName() or font["name"].getDebugName(2) or "",
                "unitsPerEm": font["head"].unitsPerEm, "ascender": hhea.ascent,
                "descender": hhea.descent, "inspectedScalars": scalars, "glyphs": glyphs}
        for key, attr in (("xHeight","sxHeight"),("capHeight","sCapHeight")):
            value = getattr(os2, attr, 0)
            if value > 0: data[key] = value
        if runs:
            data["version"] = 2
            data["shapedRuns"] = runs
        if blocks:
            catalog=json.loads((Path(__file__).resolve().parents[1]/"Catalog/unicode-repertoire.json").read_text())
            definitions={b["id"]:b for b in catalog["blocks"]}
            if len(blocks)>len(definitions) or len(set(blocks))!=len(blocks) or not set(blocks)<=set(definitions):
                raise ValueError("Invalid Unicode block selection")
            data["version"]=3
            data["unicodeVersion"]=catalog["version"]
            data["blockCoverage"]=[]
            for key in blocks:
                b=definitions[key]
                mapped=[f"U+{cp:04X}" for lo,hi in b["eligible"] for cp in range(lo,hi+1)
                        if cp in cmap and font.getGlyphID(cmap[cp])!=0]
                data["blockCoverage"].append(dict(block=key,mapped=mapped))
        if any(run["key"].get("features") for run in runs):
            data["version"]=4
            def tags(table):
                if table not in font or font[table].table.FeatureList is None:return []
                return sorted({record.FeatureTag for record in font[table].table.FeatureList.FeatureRecord
                               if re.fullmatch(r"[A-Za-z0-9]{4}",record.FeatureTag)})
            data["layoutFeatures"]={"gsub":tags("GSUB"),"gpos":tags("GPOS"),"legacyKern":"kern" in font}
        return data

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("font", type=Path)
    parser.add_argument("--sha256", required=True, help="Expected source hash from trusted lock")
    parser.add_argument("--ref", required=True)
    parser.add_argument("--face", type=int, default=0)
    parser.add_argument("--scalars", nargs="*", default=[])
    parser.add_argument("--sample-json", type=Path, help="JSON array of declared text/preset samples")
    parser.add_argument("--blocks", nargs="*", default=[], help="Curated blocks for complete cmap inventory")
    parser.add_argument("--output", type=Path, required=True)
    a = parser.parse_args()
    samples = json.loads(a.sample_json.read_text()) if a.sample_json else []
    data = extract(a.font, a.sha256, a.ref, a.face, a.scalars, samples, a.blocks)
    with a.output.open("x", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, allow_nan=False, indent=2)
        f.write("\n")
    print(f"{len(data['glyphs'])}/{len(a.scalars)} mapped, {a.output}")

if __name__ == "__main__": main()
