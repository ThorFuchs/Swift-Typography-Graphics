#!/usr/bin/env python3
"""Prepare real-font TY01 proof inputs, including a same-family second cut."""
import argparse
from pathlib import Path
from extract_outline_snapshot import extract
from make_study import write
from jsonschema import Draft202012Validator
import json

def preset(value): return {"kind":"preset","value":value}
def text(value): return {"kind":"text","value":value}

def make(out, first, first_sha, first_ref, cut, cut_sha, cut_ref, second, second_sha, second_ref, group):
    out.mkdir(parents=True,exist_ok=False)
    latin=[f"U+{cp:04X}" for cp in [*range(65,91),*range(97,123),*range(48,58)]]
    extra=["U+0020","U+00E9","U+03A9","U+2192","U+25A0","U+1F984"]
    common=preset("sample.mixed-case")
    pangram=preset("sample.pangram.en")
    waterfall=text("Quick brown fox")
    headline=text("The anatomy of type")
    body=text("Typography is the architecture of language.")
    caption=text("TYPE SPECIMEN / 01")
    a=extract(first,first_sha,first_ref,0,latin+extra,[common,pangram,preset("sample.pangram.de"),waterfall,body,caption])
    b=extract(cut,cut_sha,cut_ref,0,[],[common])
    c=extract(second,second_sha,second_ref,0,[],[common,headline])
    if a["family"] != b["family"]: raise ValueError("The first and cut fonts must share the same family metadata")
    ra,rb,rc=(x["identity"] for x in (a,b,c))
    for name,value in (("font-a.json",a),("font-cut.json",b),("font-b.json",c)):write(out/name,value)
    profiles=[
        ("font-card","identity.font-card",{"font":ra,"sample":common},{"emSize":84}),
        ("alphabet","identity.alphabet",{"font":ra},{"emSize":56,"columns":13}),
        ("pangram","identity.pangram",{"font":ra,"sample":pangram},{"emSize":58}),
        ("numerals","identity.numerals",{"font":ra},{"emSize":76,"columns":10}),
        ("glyph-grid","repertoire.glyph-grid",{"font":ra,"scalars":extra},{"emSize":64,"columns":6}),
        ("family-grid","comparison.family-grid",{"fonts":[ra,rc],"sample":common},{"emSize":80}),
        ("face-grid","comparison.face-grid",{"fonts":[ra,rb],"sample":common},{"emSize":80}),
        ("superfamily","comparison.superfamily",{"fonts":[ra,rc],"sample":common,"superfamily":group},{"emSize":76}),
        ("waterfall","comparison.waterfall",{"font":ra,"sample":waterfall,"sizes":[20,28,40,52,68,88]},{}),
        ("type-scale","comparison.type-scale",{"roles":[
            {"role":"display","font":rc,"size":76,"sample":headline,"lineHeight":96},
            {"role":"body","font":ra,"size":34,"sample":body,"lineHeight":48},
            {"role":"caption","font":ra,"size":20,"sample":caption,"lineHeight":28}]},{}),
        ("glyph-anatomy","geometry.glyph-anatomy",{"font":ra,"glyph":"U+0067"},{"emSize":380})
    ]
    validator=Draft202012Validator(json.loads((Path(__file__).resolve().parents[1]/"Schemas/request.schema.json").read_text()))
    for name,profile,data,properties in profiles:
        request={"profile":"typography."+profile,"data":data,"properties":properties}
        validator.validate(request);write(out/(name+".request.json"),request)
    print(f"Prepared {len(profiles)} validated requests and three exact-font snapshots; group label is caller-attested.")
    return out

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out",type=Path,required=True)
    for n in ("first","cut","second"):
        p.add_argument("--"+n,type=Path,required=True);p.add_argument("--"+n+"-sha",required=True);p.add_argument("--"+n+"-ref",required=True)
    p.add_argument("--group",required=True,help="Caller-attested superfamily label; not inferred from family names")
    a=p.parse_args()
    make(a.out,a.first,a.first_sha,a.first_ref,a.cut,a.cut_sha,a.cut_ref,a.second,a.second_sha,a.second_ref,a.group)
