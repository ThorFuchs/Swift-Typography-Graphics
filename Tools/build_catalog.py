#!/usr/bin/env python3
"""Generate/check R1 registry and strict profile JSON Schemas from frozen taxonomy."""
import argparse, json, re
from pathlib import Path
from shape_runs import PRESETS
ROOT = Path(__file__).resolve().parents[1]
SCALAR = {"identity.font-card", "identity.alphabet", "identity.numerals",
          "repertoire.glyph-grid", "comparison.family-grid", "geometry.glyph-anatomy"}
SHAPED = {"identity.font-card", "identity.pangram", "comparison.family-grid", "comparison.face-grid",
          "comparison.superfamily", "comparison.waterfall", "comparison.type-scale"}
IMPLEMENTED = SCALAR | SHAPED
P = r"^U\+(?:[0-9A-C][0-9A-F]{3}|D[0-7][0-9A-F]{2}|[E-F][0-9A-F]{3}|[1-9A-F][0-9A-F]{4}|10[0-9A-F]{4})$"
scalar = {"type":"string","pattern":P}
def array(items, minimum, maximum, unique=False):
    return {"type":"array","items":items,"minItems":minimum,"maxItems":maximum,"uniqueItems":unique}
def obj(properties, required=()):
    return {"type":"object","properties":properties,"required":list(required),"additionalProperties":False}
def schema(body, title):
    return {"$schema":"https://json-schema.org/draft/2020-12/schema","title":title,**body}
font = obj({"ref":{"type":"string","minLength":1,"maxLength":120},
            "sha256":{"type":"string","pattern":"^[0-9a-f]{64}$"},
            "faceIndex":{"type":"integer","minimum":0,"maximum":65535}},
           ("ref","sha256","faceIndex"))
size = {"type":"number","minimum":16,"maximum":512}
lang = {"type":"string","pattern":"^[A-Za-z0-9-]{1,32}$"}
script = {"enum":["Latn","Grek"]}
sample = {"oneOf":[
    obj({"kind":{"const":"text"},"value":{"type":"string","minLength":1,"maxLength":512},"language":lang,"script":script},("kind","value")),
    obj({"kind":{"const":"preset"},"value":{"enum":list(PRESETS)},"language":lang,"script":script},("kind","value"))
]}
role = obj({"role":{"type":"string","minLength":1,"maxLength":60},"font":font,"size":size,"sample":sample,
            "lineHeight":{"type":"number","minimum":16,"maximum":1024}},("role","font","size","sample"))
def variants(key):
    out=[]
    if key in SCALAR:
        prop={"emSize":size,"showCodepoints":{"type":"boolean"}}
        if key == "comparison.family-grid":
            d=obj({"fonts":array(font,2,8,True),"scalars":array(scalar,1,16,True)},("fonts","scalars"))
        elif key == "geometry.glyph-anatomy":
            d=obj({"font":font,"glyph":scalar},("font","glyph"))
        else:
            d=obj({"font":font,"scalars":array(scalar,1,128,True)},
                  ("font","scalars") if key=="repertoire.glyph-grid" else ("font",))
            prop["columns"]={"type":"integer","minimum":1,"maximum":16}
        out.append((d,obj(prop)))
    if key in SHAPED:
        prop=obj({"emSize":size})
        if key in ("identity.font-card","identity.pangram"):
            d=obj({"font":font,"sample":sample},("font","sample") if key=="identity.font-card" else ("font",))
        elif key in ("comparison.family-grid","comparison.face-grid","comparison.superfamily"):
            props={"fonts":array(font,2,8,True),"sample":sample}
            required=["fonts","sample"]
            if key=="comparison.superfamily":
                props["superfamily"]={"type":"string","minLength":1,"maxLength":120}
                required.append("superfamily")
            d=obj(props,required)
        elif key=="comparison.waterfall":
            d=obj({"font":font,"sample":sample,"sizes":array(size,2,12,True)},("font","sizes"))
            prop=obj({})
        else:
            d=obj({"roles":array(role,1,12)},("roles",))
            prop=obj({})
        out.append((d,prop))
    return out
def output():
    entries, requests, files=[],[],{}
    for line in (ROOT/"Design/TY-R0.md").read_text().splitlines():
        if not re.match(r"^\| (identity|repertoire|comparison|geometry|shaping|variation)\.",line):continue
        key,data,props,phase=[v.strip() for v in line.strip("|").split("|")]
        profile="typography."+key
        entry={"id":profile,"family":key.split(".")[0],"phase":phase,
               "status":"ty01-renderer-candidate" if key in IMPLEMENTED else "planned",
               "targetData":data,"targetProperties":props}
        v=variants(key)
        if v:
            entry["modes"]=(["scalar"] if key in SCALAR else [])+(["shaped"] if key in SHAPED else [])
            for d,pr in v:
                requests.append(obj({"profile":{"const":profile},"data":d,"properties":pr},("profile","data","properties")))
            for i,name in enumerate(("data","properties")):
                path=f"Schemas/{key}.{name}.schema.json"
                entry[name+"Schema"]=path
                # Properties overlap for dual-mode profiles; full request oneOf binds exact mode.
                body=v[0][i] if len(v)==1 else {"anyOf":[x[i] for x in v]}
                files[path]=schema(body,profile+" "+name)
        entries.append(entry)
    assert len(entries)==25 and len(IMPLEMENTED)==11 and len(requests)==13
    files["Catalog/profiles.json"]={"version":2,"engine":"typography","qualification":"source-candidate","profiles":entries}
    files["Catalog/sample-presets.json"]={"version":1,"samples":{k:{"text":v[0],"language":v[1],"script":v[2]} for k,v in PRESETS.items()}}
    files["Schemas/request.schema.json"]=schema({"oneOf":requests},"Typography TY01 request")
    return files

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--check",action="store_true");a=p.parse_args()
    for path,data in output().items():
        target=ROOT/path
        content=json.dumps(data,indent=2,ensure_ascii=False)+"\n"
        if a.check:assert target.read_text()==content,f"Out of date: {path}"
        else:target.parent.mkdir(parents=True,exist_ok=True);target.write_text(content)
    print("25 profiles; 11 renderer candidates; 13 request variants;", "contracts match" if a.check else "catalog generated")
