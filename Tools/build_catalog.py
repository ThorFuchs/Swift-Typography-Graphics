#!/usr/bin/env python3
"""Generate/check catalog and R0 JSON Schemas from the frozen design taxonomy."""
import argparse, json, re
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
IMPLEMENTED = {"identity.font-card", "identity.alphabet", "identity.numerals",
               "repertoire.glyph-grid", "comparison.family-grid", "geometry.glyph-anatomy"}
P = r"^U\+(?:[0-9A-C][0-9A-F]{3}|D[0-7][0-9A-F]{2}|[E-F][0-9A-F]{3}|[1-9A-F][0-9A-F]{4}|10[0-9A-F]{4})$"
scalar = {"type": "string", "pattern": P}
font = {"type": "object", "additionalProperties": False,
        "required": ["ref", "sha256", "faceIndex"],
        "properties": {"ref": {"type": "string", "minLength": 1, "maxLength": 120},
                       "sha256": {"type": "string", "pattern": "^[0-9a-f]{64}$"},
                       "faceIndex": {"type": "integer", "minimum": 0, "maximum": 65535}}}
def array(items, minimum, maximum, unique=False):
    return {"type": "array", "items": items, "minItems": minimum, "maxItems": maximum, "uniqueItems": unique}
def obj(properties, required=()):
    return {"type": "object", "properties": properties, "required": list(required), "additionalProperties": False}
def schema(body, title):
    return {"$schema": "https://json-schema.org/draft/2020-12/schema", "title": title, **body}
def output():
    entries, requests, files = [], [], {}
    for line in (ROOT / "Design/TY-R0.md").read_text().splitlines():
        if not re.match(r"^\| (identity|repertoire|comparison|geometry|shaping|variation)\.", line): continue
        key, data, props, phase = [v.strip() for v in line.strip("|").split("|")]
        profile = "typography." + key
        entry = {"id": profile, "family": key.split(".")[0], "phase": phase,
                 "status": "r0-scalar-renderer" if key in IMPLEMENTED else "planned",
                 "targetData": data, "targetProperties": props}
        if key in IMPLEMENTED:
            prop = {"emSize": {"type": "number", "minimum": 16, "maximum": 512}, "showCodepoints": {"type": "boolean"}}
            if key == "comparison.family-grid":
                d = obj({"fonts": array(font, 2, 8), "scalars": array(scalar, 1, 16, True)}, ("fonts", "scalars"))
            elif key == "geometry.glyph-anatomy":
                d = obj({"font": font, "glyph": scalar}, ("font", "glyph"))
            else:
                required = ["font"] + (["scalars"] if key == "repertoire.glyph-grid" else [])
                d = obj({"font": font, "scalars": array(scalar, 1, 128, True)}, required)
                prop["columns"] = {"type": "integer", "minimum": 1, "maximum": 16}
            pr = obj(prop)
            request = obj({"profile": {"const": profile}, "data": d, "properties": pr}, ("profile", "data", "properties"))
            requests.append(request)
            for name, body in (("data", d), ("properties", pr)):
                path = f"Schemas/{key}.{name}.schema.json"
                entry[name + "Schema"] = path
                files[path] = schema(body, profile + " " + name)
        entries.append(entry)
    assert len(entries) == 25 and len(requests) == 6
    files["Catalog/profiles.json"] = {"version": 1, "engine": "typography", "qualification": "source-candidate", "profiles": entries}
    files["Schemas/request.schema.json"] = schema({"oneOf": requests}, "Typography R0 scalar specimen request")
    return files

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--check", action="store_true")
    a = p.parse_args()
    for path, data in output().items():
        target = ROOT / path
        content = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
        if a.check:
            assert target.read_text() == content, f"Out of date: {path}"
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content)
    print("25 profiles; 6 R0 request variants;", "contracts match" if a.check else "catalog generated")
