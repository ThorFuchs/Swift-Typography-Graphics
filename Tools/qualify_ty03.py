#!/usr/bin/env python3
"""Real-font analytical studies, checked against source metrics and native SVG data."""
import argparse, hashlib, json, subprocess, sys
import xml.etree.ElementTree as ET
from pathlib import Path
from fontTools.ttLib import TTFont
from jsonschema import Draft202012Validator
from prepare_request import prepare
from make_study import write
ROOT=Path(__file__).resolve().parents[1]
NS="{http://www.w3.org/2000/svg}"
def sample(t):return dict(kind="text",value=t)
def trial(label,**features):return dict(label=label,features=[dict(tag=k,value=v) for k,v in features.items()])
def adv(run):return sum(g["xAdvance"] for g in run["glyphs"])
def ids(run):return [g["glyphID"] for g in run["glyphs"]]
def positions(run):return [(g["xAdvance"],g["xOffset"],g["yOffset"]) for g in run["glyphs"]]
def qualify(out, paths, native):
    subprocess.run([sys.executable,str(ROOT/"Tools/build_catalog.py"),"--check"],check=True)
    schemas=list((ROOT/"Schemas").glob("*.json"))
    for s in schemas:Draft202012Validator.check_schema(json.loads(s.read_text()))
    v=Draft202012Validator(json.loads((ROOT/"Schemas/request.schema.json").read_text()))
    out.mkdir(parents=True,exist_ok=False)
    refs=[dict(ref="audit."+n,sha256=hashlib.sha256(p.read_bytes()).hexdigest(),faceIndex=0) for n,p in zip(("sans","serif","numerals"),paths)]
    write(out/"manifest.json",[dict(identity=r,path=str(p.resolve())) for r,p in zip(refs,paths)])
    a,b,c=refs
    requests=[
        ("spacing","geometry.spacing",dict(font=b,scalars=["U+0041","U+0054","U+0066","U+006A","U+0067","U+0020"]),dict(emSize=155)),
        ("kerning","geometry.kerning-pairs",dict(font=a,samples=[sample(x) for x in ["AV","To","WA","HH"]]),dict(emSize=100)),
        ("ligatures","shaping.ligatures",dict(font=a,samples=[sample(x) for x in ["office","st"]]),dict(emSize=83)),
        ("numeral-styles","shaping.numeral-styles",dict(font=c),dict(emSize=65)),
        ("numeral-no-effect","shaping.numeral-styles",dict(font=a),dict(emSize=65)),
        ("diacritics","shaping.diacritics",dict(font=a,samples=[sample("x\u0323\u0301"),sample("a\u0301")]),dict(emSize=120)),
        ("feature-proof","shaping.feature-proof",dict(font=a,sample=sample("office AV"),trials=[
            trial("Default"),trial("No ligatures or kern",liga=0,kern=0),trial("Unknown tag",zzzz=1)]),dict(emSize=70))
    ]
    bad=0;run_count=0;glyph_count=0;effects={}
    for name,key,d,props in requests:
        request=dict(profile="typography."+key,data=d,properties=props)
        v.validate(request)
        for invalid in ({**request,"unknown":True},{**request,"properties":{"unknown":1}},{**request,"data":{}}):
            assert not v.is_valid(invalid),(name,invalid);bad+=1
        src=out/(name+".request.json");write(src,request)
        target=out/name
        snapshots=prepare(src,out/"manifest.json",target)
        sp=json.loads(snapshots[0].read_text())
        runs=sp.get("shapedRuns",[])
        run_count+=len(runs);glyph_count+=sum(len(r["glyphs"]) for r in runs)
        path=paths[refs.index(d["font"])]
        with TTFont(path) as f:
            if name=="spacing":
                for glyph in sp["glyphs"]:
                    gn=f.getBestCmap()[int(glyph["scalar"][2:],16)]
                    assert glyph["advance"]==f["hmtx"][gn][0]
                effects["spacingGlyphs"]=len(sp["glyphs"])
            else:
                assert sp["version"]==4
                for tab in ["GSUB","GPOS"]:
                    features=set(r.FeatureTag for r in f[tab].table.FeatureList.FeatureRecord) if tab in f and f[tab].table.FeatureList else set()
                    assert set(sp["layoutFeatures"][tab.lower()])=={x for x in features if len(x)==4 and x.isascii() and x.isalnum()}
                assert sp["layoutFeatures"]["legacyKern"]==("kern" in f)
                assert all(0<g["glyphID"]<len(f.getGlyphOrder()) for r in runs for g in r["glyphs"])
                if name=="kerning":
                    nominal=sum(f["hmtx"][f.getBestCmap()[ord(x)]][0] for x in "AV")
                    assert adv(runs[0])==nominal and adv(runs[1])<nominal
                    assert positions(runs[6])==positions(runs[7]) # HH unchanged
                    effects["AV"]=[adv(runs[0]),adv(runs[1])]
                elif name=="ligatures":
                    assert len(ids(runs[0]))==6 and len(ids(runs[1]))<6
                    assert len(ids(runs[3]))==2 and len(ids(runs[5]))<2
                    effects["officeGlyphs"]=[len(ids(runs[0])),len(ids(runs[1]))]
                    effects["stGlyphs"]=[len(ids(runs[3])),len(ids(runs[5]))]
                elif name=="numeral-styles":
                    assert len({g["xAdvance"] for g in runs[0]["glyphs"]})==1
                    assert len({g["xAdvance"] for g in runs[1]["glyphs"]})>1
                    assert ids(runs[0])!=ids(runs[2])
                    effects["numeralAdvances"]=[[g["xAdvance"] for g in r["glyphs"]] for r in runs]
                elif name=="numeral-no-effect":
                    assert all(ids(r)==ids(runs[0]) and positions(r)==positions(runs[0]) for r in runs)
                    effects["numeralNoEffect"]=True
                elif name=="diacritics":
                    assert positions(runs[0])!=positions(runs[1])
                    assert ids(runs[2])==ids(runs[3]) and positions(runs[2])==positions(runs[3])
                    effects["markOffsetsWithout"]=[g["xOffset"] for g in runs[0]["glyphs"]]
                    effects["markOffsetsWith"]=[g["xOffset"] for g in runs[1]["glyphs"]]
                elif name=="feature-proof":
                    assert ids(runs[0])!=ids(runs[1])
                    assert ids(runs[0])==ids(runs[2]) and positions(runs[0])==positions(runs[2])
                    effects["unknownTagNoEffect"]=True
        if native:
            bin_path=subprocess.check_output(["swift","build","--show-bin-path"],cwd=ROOT,text=True).strip()
            svg=out/(name+".svg")
            subprocess.run([str(Path(bin_path)/"typography-atlas"),"--plain",str(src.resolve()),str(svg.resolve()),*[str(p.resolve()) for p in snapshots]],check=True)
            tree=ET.parse(svg).getroot()
            assert tree.tag==NS+"svg" and 0<float(tree.attrib["width"])<=12000 and 0<float(tree.attrib["height"])<=12000
            assert tree.findall(".//"+NS+"path")
            if name=="spacing":
                groups=[g for g in tree.iter(NS+"g") if "data-codepoint" in g.attrib]
                assert len(groups)==len(sp["glyphs"])
                for node,glyph in zip(groups,sp["glyphs"]):
                    assert node.attrib["data-codepoint"]==glyph["scalar"]
                    assert float(node.attrib["data-advance"])==glyph["advance"]
            else:
                groups=[g for g in tree.iter(NS+"g") if "data-trial" in g.attrib]
                assert len(groups)==len(runs)
                for node,run in zip(groups,runs):
                    assert float(node.attrib["data-advance"])==adv(run)
                    assert node.attrib["data-glyph-ids"]==",".join(map(str,ids(run)))
                    expected_settings=",".join(f"{f['tag']}={f['value']}" for f in run["key"].get("features",[]))
                    assert node.attrib["data-settings"]==expected_settings
                    children=[g for g in node.iter(NS+"g") if "data-glyph-id" in g.attrib]
                    assert len(children)==len(run["glyphs"])
                    for n,g in zip(children,run["glyphs"]):
                        assert int(n.attrib["data-glyph-id"])==g["glyphID"]
                        assert int(n.attrib["data-cluster"])==g["cluster"]
                        assert tuple(float(n.attrib[k]) for k in ("data-x-advance","data-x-offset","data-y-offset"))==(g["xAdvance"],g["xOffset"],g["yOffset"])
                        assert bool(n.findall(NS+"path"))==bool(g["outline"])
                if name=="numeral-no-effect":assert sum(n.attrib["data-effect"]=="No observed difference" for n in groups)==3
                if name=="feature-proof":assert groups[-1].attrib["data-effect"]=="No observed difference"
                if name=="diacritics":
                    labels=[n.text or "" for n in tree.iter(NS+"text")]
                    assert "Max offset delta |x| 90.000 · |y| 1.000" in labels
                    assert sum(t.startswith("Max offset delta |x| 0.000") for t in labels)==3
    if native:assert len(list(out.glob("*.svg")))==len(requests)
    reg=json.loads((ROOT/"Catalog/profiles.json").read_text())
    evidence=dict(registry=len(reg["profiles"]),rendererCandidates=sum(x["status"]!="planned" for x in reg["profiles"]),
                  schemas=len(schemas),validRequests=len(requests),invalidRequests=bad,shapedTrials=run_count,
                  positionedGlyphs=glyph_count,nativeRender=len(requests) if native else 0,
                  sourceFonts=refs,effects=effects)
    write(out/"qualification.json",evidence)
    print(json.dumps(evidence,indent=2))
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("sans",type=Path);p.add_argument("serif",type=Path);p.add_argument("numerals",type=Path)
    p.add_argument("--out",type=Path,required=True);p.add_argument("--native",action="store_true");a=p.parse_args()
    qualify(a.out,[a.sans,a.serif,a.numerals],a.native)
