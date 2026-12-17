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
ATLAS = {"repertoire.unicode-block","repertoire.coverage-matrix","geometry.outline-points","geometry.proportions"}
ANALYTICAL = {"geometry.spacing","geometry.kerning-pairs","shaping.ligatures","shaping.numeral-styles","shaping.diacritics","shaping.feature-proof"}
VARIABLE={"variation.axis-strip","variation.axis-matrix","variation.named-instances"}
COLOR={"repertoire.emoji-atlas"}
IMPLEMENTED = SCALAR | SHAPED | ATLAS | ANALYTICAL | VARIABLE | COLOR
from advanced_snapshot import GROUPS
UCD=json.loads((ROOT/"Catalog/unicode-repertoire.json").read_text())
block={"enum":[b["id"] for b in UCD["blocks"]]}
version={"const":UCD["version"]}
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
feature = obj({"tag":{"type":"string","pattern":"^[A-Za-z0-9]{4}$"},"value":{"type":"integer","minimum":0,"maximum":65535}},("tag","value"))
trial = obj({"label":{"type":"string","minLength":1,"maxLength":60},"features":array(feature,0,12,True)},("label","features"))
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
    if key=="repertoire.glyph-grid":
        out.append((obj({"font":font,"probe":{"enum":list(UCD["probes"])}},("font","probe")),
                    obj({"emSize":size,"showCodepoints":{"type":"boolean"},"columns":{"type":"integer","minimum":1,"maximum":16}})))
    if key=="repertoire.unicode-block":
        out.append((obj({"font":font,"block":block,"unicodeVersion":version},("font","block","unicodeVersion")),
                    obj({"emSize":size,"page":{"type":"integer","minimum":1,"maximum":256},
                         "rowsPerPage":{"type":"integer","minimum":1,"maximum":16}})))
    if key=="repertoire.coverage-matrix":
        out.append((obj({"fonts":array(font,1,8,True),"blocks":array(block,1,24,True),"unicodeVersion":version},
                        ("fonts","blocks","unicodeVersion")),obj({})))
    if key=="geometry.outline-points":
        out.append((obj({"font":font,"glyph":scalar},("font","glyph")),obj({"emSize":size,"showHandles":{"type":"boolean"}})))
    if key=="geometry.proportions":
        out.append((obj({"fonts":array(font,2,8,True),"glyph":scalar},("fonts","glyph")),
                    obj({"emSize":size,"normalization":{"enum":["equal-em","ink-height","cap-height","x-height"]}})))
    if key in ANALYTICAL:
        if key=="geometry.spacing":
            d=obj({"font":font,"scalars":array(scalar,1,8,True)},("font","scalars"))
        elif key=="shaping.numeral-styles":
            d=obj({"font":font,"sample":sample},("font",))
        elif key=="shaping.feature-proof":
            d=obj({"font":font,"sample":sample,"trials":array(trial,2,6)},("font","sample","trials"))
        else:
            d=obj({"font":font,"samples":array(sample,1,6,True)},("font","samples"))
        out.append((d,obj({"emSize":size})))
    if key in VARIABLE:
        tag={"type":"string","pattern":"^[ -~]{4}$"}
        coord=obj({"tag":tag,"value":{"type":"number"}},("tag","value"))
        def axis(n):return obj({"tag":tag,"values":array({"type":"number"},2,n,True)},("tag","values"))
        props={"font":font,"sample":sample}
        required=["font","sample"]
        if key=="variation.axis-strip":
            props.update(x=axis(8),fixed=array(coord,0,16,True));required.append("x")
        elif key=="variation.axis-matrix":
            props.update(x=axis(5),y=axis(5),fixed=array(coord,0,16,True));required+=["x","y"]
        else:props["instances"]=array({"type":"integer","minimum":0,"maximum":255},1,32,True)
        out.append((obj(props,required),obj({"emSize":size})))
    if key in COLOR:
        out.append((obj({"font":font,"emojiGroup":{"enum":GROUPS},"emojiVersion":{"const":"17.0.0"}},
                        ("font","emojiGroup","emojiVersion")),obj({"emSize":size,"page":{"type":"integer","minimum":1,"maximum":5000},
                        "pageSize":{"type":"integer","minimum":1,"maximum":32},"columns":{"type":"integer","minimum":1,"maximum":8},
                        "showCodepoints":{"type":"boolean"}})))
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
               "status":"ty05-renderer-candidate" if key in COLOR else "ty04-renderer-candidate" if key in VARIABLE else "ty03-renderer-candidate" if key in ANALYTICAL else "ty02-renderer-candidate" if key in ATLAS else "ty01-renderer-candidate" if key in IMPLEMENTED else "planned",
               "targetData":data,"targetProperties":props}
        v=variants(key)
        if v:
            entry["modes"]=(["scalar"] if key in SCALAR else [])+(["shaped"] if key in SHAPED else [])+(["cmap"] if key=="repertoire.coverage-matrix" else ["scalar"] if key in ATLAS or key=="geometry.spacing" else [])+(["shaped"] if key in ANALYTICAL and key!="geometry.spacing" else [])
            if key in VARIABLE: entry["modes"]=["variable-shaped"]
            if key in COLOR: entry["modes"]=["colrv0-sequence"]
            for d,pr in v:
                requests.append(obj({"profile":{"const":profile},"data":d,"properties":pr},("profile","data","properties")))
            for i,name in enumerate(("data","properties")):
                path=f"Schemas/{key}.{name}.schema.json"
                entry[name+"Schema"]=path
                # Properties overlap for dual-mode profiles; full request oneOf binds exact mode.
                body=v[0][i] if len(v)==1 else {"anyOf":[x[i] for x in v]}
                files[path]=schema(body,profile+" "+name)
        entries.append(entry)
    assert len(entries)==25 and len(IMPLEMENTED)==25 and len(requests)==28
    files["Catalog/profiles.json"]={"version":6,"engine":"typography","qualification":"source-candidate","profiles":entries}
    files["Catalog/sample-presets.json"]={"version":1,"samples":{k:{"text":v[0],"language":v[1],"script":v[2]} for k,v in PRESETS.items()}}
    files["Schemas/request.schema.json"]=schema({"oneOf":requests},"Typography TY05 request")
    return files

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--check",action="store_true");a=p.parse_args()
    for path,data in output().items():
        target=ROOT/path
        content=json.dumps(data,indent=2,ensure_ascii=False)+"\n"
        if a.check:assert target.read_text()==content,f"Out of date: {path}"
        else:target.parent.mkdir(parents=True,exist_ok=True);target.write_text(content)
    print("25 profiles; 25 renderer candidates; 28 request variants;", "contracts match" if a.check else "catalog generated")
