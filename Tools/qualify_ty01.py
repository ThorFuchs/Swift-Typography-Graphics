#!/usr/bin/env python3
"""Contract, real HarfBuzz/outline and optional native SVG witness gates."""
import argparse, hashlib, json, re, subprocess, sys, tempfile
import xml.etree.ElementTree as ET
from pathlib import Path
from fontTools.ttLib import TTFont
from jsonschema import Draft202012Validator
from make_ty01_study import make
from extract_outline_snapshot import extract
ROOT=Path(__file__).resolve().parents[1]
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def qualify(a,b,c,out):
    subprocess.run([sys.executable,str(ROOT/"Tools/build_catalog.py"),"--check"],check=True)
    reg=json.loads((ROOT/"Catalog/profiles.json").read_text())
    swift=(ROOT/"Sources/TypographyGraphics/Profiles.swift").read_text()
    assert {x["id"] for x in reg["profiles"]}==set(re.findall(r'case \w+ = "(typography\.[^"]+)"',swift))
    preset=json.loads((ROOT/"Catalog/sample-presets.json").read_text())["samples"]
    for k,v in preset.items():
        assert k in swift and v["text"] in swift
    schemas=list((ROOT/"Schemas").glob("*.json"))
    for f in schemas:Draft202012Validator.check_schema(json.loads(f.read_text()))
    v=Draft202012Validator(json.loads((ROOT/"Schemas/request.schema.json").read_text()))
    make(out,a,digest(a),"audit.sans",b,digest(b),"audit.sans.bold",c,digest(c),"audit.serif","DejaVu")
    count=0
    for p in sorted(out.glob("*.request.json")):
        x=json.loads(p.read_text());v.validate(x);count+=1
        for invalid in ({**x,"unknown":True},{**x,"properties":{"unknown":1}},{**x,"data":{}}):
            assert not v.is_valid(invalid),(p,invalid)
    snapshot=extract(a,digest(a),"audit.sans",0,["U+0041","U+0056","U+0020"],
                     [{"kind":"text","value":"office"},{"kind":"text","value":"AV"},
                      {"kind":"text","value":"e\u0301"},{"kind":"preset","value":"sample.greek"}])
    runs={r["key"]["text"]:r for r in snapshot["shapedRuns"]}
    assert len(runs["office"]["glyphs"])<len("office"), "Expected DejaVu ligature witness"
    with TTFont(a) as f:
        cmap=f.getBestCmap(); expected=sum(f["hmtx"][cmap[ord(g)]][0] for g in "AV")
        actual=sum(g["xAdvance"] for g in runs["AV"]["glyphs"])
        assert actual<expected,(actual,expected)
        assert f["head"].unitsPerEm==snapshot["unitsPerEm"]
    assert len(runs["e\u0301"]["glyphs"])==1
    assert all(g["glyphID"]>0 for run in runs.values() for g in run["glyphs"])
    for run in runs.values():
        boundaries={len(run["key"]["text"][:i].encode()) for i in range(len(run["key"]["text"]))}
        assert all(g["cluster"] in boundaries for g in run["glyphs"])
    try: extract(a,"0"*64,"audit.sans",0,["U+0041"])
    except ValueError as exc: assert "SHA-256" in str(exc)
    else: raise AssertionError("Wrong hash accepted")
    evidence={"registry":len(reg["profiles"]),"rendererCandidates":sum(x["status"]=="ty01-renderer-candidate" for x in reg["profiles"]),
              "schemas":len(schemas),"validRequests":count,"invalidRequests":count*3,
              "shaper":runs["office"]["backend"],"officeGlyphs":len(runs["office"]["glyphs"]),
              "officeScalars":len("office"),"AVUnkernedAdvance":expected,"AVShapedAdvance":actual,
              "combiningAcuteGlyphs":len(runs["e\u0301"]["glyphs"]),"sourceHash":digest(a),
              "cutHash":digest(b),"secondHash":digest(c),"nativeRender":"not-run"}
    (out/"qualification.json").write_text(json.dumps(evidence,indent=2)+"\n")
    print(json.dumps(evidence,indent=2))
    if args.native:
        subprocess.run(["bash",str(ROOT/"Tools/render_ty01_study.sh"),str(out)],cwd=ROOT,check=True)
        for path in out.glob("*.svg"):
            node=ET.parse(path).getroot()
            assert node.tag=="{http://www.w3.org/2000/svg}svg"
            assert 0<float(node.attrib["width"])<=12000 and 0<float(node.attrib["height"])<=12000
            assert node.findall(".//{http://www.w3.org/2000/svg}path"),path
        assert len(list(out.glob("*.svg")))==11
        evidence["nativeRender"]="11/11 parsed SVG path witnesses; visual review separate"
        (out/"qualification.json").write_text(json.dumps(evidence,indent=2)+"\n")
        print(evidence["nativeRender"])
if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("first",type=Path);p.add_argument("cut",type=Path);p.add_argument("second",type=Path)
    p.add_argument("--out",type=Path,required=True);p.add_argument("--native",action="store_true")
    args=p.parse_args()
    qualify(args.first,args.cut,args.second,args.out)
