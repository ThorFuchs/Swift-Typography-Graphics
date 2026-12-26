#!/usr/bin/env python3
"""TY02 real-font end-to-end gates; validate against direct cmap evidence."""
import argparse, hashlib, json, subprocess, sys
import xml.etree.ElementTree as ET
from pathlib import Path
from fontTools.ttLib import TTFont
from jsonschema import Draft202012Validator
from prepare_request import prepare, UCD, BLOCKS, page_scalars
from make_study import write
ROOT=Path(__file__).resolve().parents[1]
NS="{http://www.w3.org/2000/svg}"
def qualify(out, paths, native):
    subprocess.run([sys.executable,str(ROOT/"Tools/build_unicode_catalog.py"),"--check"],check=True)
    subprocess.run([sys.executable,str(ROOT/"Tools/build_catalog.py"),"--check"],check=True)
    schemas=list((ROOT/"Schemas").glob("*.json"))
    for s in schemas:Draft202012Validator.check_schema(json.loads(s.read_text()))
    v=Draft202012Validator(json.loads((ROOT/"Schemas/request.schema.json").read_text()))
    out.mkdir(parents=True,exist_ok=False)
    refs=[dict(ref="audit."+n,sha256=hashlib.sha256(p.read_bytes()).hexdigest(),faceIndex=0) for n,p in zip(("sans","sans.bold","serif"),paths)]
    write(out/"manifest.json",[dict(identity=r,path=str(p.resolve())) for r,p in zip(refs,paths)])
    a,b,c=refs
    requests=[
        ("basic-latin","repertoire.unicode-block",dict(font=a,block="basic-latin",unicodeVersion=UCD["version"]),dict(emSize=40)),
        ("greek-page-1","repertoire.unicode-block",dict(font=a,block="greek-and-coptic",unicodeVersion=UCD["version"]),dict(emSize=40,rowsPerPage=5)),
        ("greek-page-2","repertoire.unicode-block",dict(font=a,block="greek-and-coptic",unicodeVersion=UCD["version"]),dict(emSize=40,rowsPerPage=5,page=2)),
        ("currency","repertoire.unicode-block",dict(font=c,block="currency-symbols",unicodeVersion=UCD["version"]),dict(emSize=40)),
        ("coverage","repertoire.coverage-matrix",dict(fonts=refs,blocks=list(BLOCKS),unicodeVersion=UCD["version"]),{}),
        *[(name,"repertoire.glyph-grid",dict(font=a,probe=name),dict(emSize=64,columns=7)) for name in UCD["probes"]],
        ("outline","geometry.outline-points",dict(font=c,glyph="U+0067"),dict(emSize=420)),
        ("anatomy","geometry.glyph-anatomy",dict(font=c,glyph="U+0067"),dict(emSize=350)),
        ("proportions-em","geometry.proportions",dict(fonts=refs,glyph="U+0061"),dict(emSize=360,normalization="equal-em")),
        ("proportions-ink","geometry.proportions",dict(fonts=refs,glyph="U+0061"),dict(emSize=200,normalization="ink-height")),
    ]
    cmap={}
    for r,p in zip(refs,paths):
        with TTFont(p) as f:
            cmap[r["ref"]]={cp for cp,name in f.getBestCmap().items() if f.getGlyphID(name)!=0}
    bad=0; cells=0; coverage_cells=0
    catalog_counts={b["id"]:sum(hi-lo+1 for lo,hi in b["eligible"]) for b in UCD["blocks"]}
    assert catalog_counts["basic-latin"]==95
    for name,key,d,props in requests:
        request=dict(profile="typography."+key,data=d,properties=props)
        v.validate(request)
        for invalid in ({**request,"unknown":True},{**request,"properties":{"unknown":1}},{**request,"data":{}}):
            assert not v.is_valid(invalid),(name,invalid);bad+=1
        src=out/(name+".request.json");write(src,request)
        target=out/name
        snapshots=prepare(src,out/"manifest.json",target)
        for snap in snapshots:
            sp=json.loads(snap.read_text()); chars=cmap[sp["identity"]["ref"]]
            assert {g["scalar"] for g in sp["glyphs"]}=={s for s in sp["inspectedScalars"] if int(s[2:],16) in chars}
            for proof in sp.get("blockCoverage",[]):
                eligible={cp for lo,hi in BLOCKS[proof["block"]]["eligible"] for cp in range(lo,hi+1)}
                assert set(proof["mapped"])=={f"U+{cp:04X}" for cp in eligible&chars}
                coverage_cells+=1
        if key=="repertoire.unicode-block":
            p=props;expected=page_scalars(d["block"],p.get("page",1),p.get("rowsPerPage",8))
            assert json.loads(snapshots[0].read_text())["inspectedScalars"]==expected
        if native:
            bin_path=subprocess.check_output(["swift","build","--show-bin-path"],cwd=ROOT,text=True).strip()
            svg=out/(name+".svg")
            subprocess.run([str(Path(bin_path)/"typography-atlas"),"--plain",str(src.resolve()),str(svg.resolve()),*[str(p.resolve()) for p in snapshots]],check=True)
            tree=ET.parse(svg).getroot()
            assert tree.tag==NS+"svg" and 0<float(tree.attrib["width"])<=12000 and 0<float(tree.attrib["height"])<=12000
            assert not any("nan" in e.attrib.get("transform","").lower() for e in tree.iter())
            if key=="repertoire.coverage-matrix":
                groups=[g for g in tree.iter(NS+"g") if "data-block" in g.attrib]
                assert len(groups)==len(refs)*len(BLOCKS)
                for g in groups:
                    at=g.attrib; eligible={cp for lo,hi in BLOCKS[at["data-block"]]["eligible"] for cp in range(lo,hi+1)}
                    assert int(at["data-eligible"])==len(eligible)
                    assert int(at["data-mapped"])==len(eligible&cmap[at["data-font"]])
            else:assert tree.findall(".//"+NS+"path")
            if key=="repertoire.unicode-block":
                groups=[g for g in tree.iter(NS+"g") if "data-codepoint" in g.attrib]
                bdef=BLOCKS[d["block"]];start=bdef["first"]+(props.get("page",1)-1)*props.get("rowsPerPage",8)*16
                stop=min(bdef["last"],start+props.get("rowsPerPage",8)*16-1)
                assert [g.attrib["data-codepoint"] for g in groups]==[f"U+{cp:04X}" for cp in range(start,stop+1)]
                for g in groups:
                    cp=int(g.attrib["data-codepoint"][2:],16)
                    state=g.attrib["data-state"]
                    if any(lo<=cp<=hi for lo,hi in bdef["nonprinting"]):assert state=="excluded"
                    elif not any(lo<=cp<=hi for lo,hi in bdef["eligible"]):assert state=="reserved"
                    elif cp not in cmap[d["font"]["ref"]]:assert state=="missing"
                    else:assert state in ("mapped","empty")
                    assert bool(g.findall(NS+"path"))==(state=="mapped")
                cells+=len(groups)
            if name=="outline":assert tree.findall(".//"+NS+"circle") and any("stroke-dasharray" in e.attrib for e in tree.iter())
            if name=="proportions-ink":
                labels=[e.text for e in tree.iter(NS+"text")]
                assert sum("× 200.000 px" in t for t in labels)==3
    if native:assert len(list(out.glob("*.svg")))==len(requests)
    reg=json.loads((ROOT/"Catalog/profiles.json").read_text())
    evidence=dict(unicodeVersion=UCD["version"],denominatorPolicy=UCD["policy"],curatedBlocks=len(BLOCKS),
                  probes=len(UCD["probes"]),registry=len(reg["profiles"]),rendererCandidates=sum(x["status"]!="planned" for x in reg["profiles"]),
                  schemas=len(schemas),validRequests=len(requests),invalidRequests=bad,
                  independentCoverageCells=coverage_cells,atlasCells=cells,nativeRender=len(requests) if native else 0,
                  sourceFonts=refs,catalogDenominators=catalog_counts)
    write(out/"qualification.json",evidence)
    print(json.dumps(evidence,indent=2))
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("first",type=Path);p.add_argument("cut",type=Path);p.add_argument("second",type=Path)
    p.add_argument("--out",type=Path,required=True);p.add_argument("--native",action="store_true");a=p.parse_args()
    qualify(a.out,[a.first,a.cut,a.second],a.native)
