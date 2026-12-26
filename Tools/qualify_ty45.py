#!/usr/bin/env python3
"""Real pinned TY04/TY05 fixture qualification; native renderer and independent witnesses."""
import argparse, hashlib, json, subprocess, sys
from pathlib import Path
from collections import Counter
import xml.etree.ElementTree as ET
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from jsonschema import Draft202012Validator
from advanced_snapshot import GROUPS, OPENMOJI_FONT, OPENMOJI_CATALOG, verified, outline, color_glyph
from make_study import write
from prepare_request import prepare, ROOT
from shape_runs import HarfBuzz

ROBOTO="d7598e12c5dbef095ff8272cfc55da0250bd07fbdecbac8a530b9b277872a134"
def qualify(roboto, emoji, catalog, out, native):
    out.mkdir(parents=True,exist_ok=False)
    subprocess.run([sys.executable,str(ROOT/"Tools/build_catalog.py"),"--check"],check=True)
    ref=dict(ref="sans.roboto",sha256=ROBOTO,faceIndex=0)
    er=dict(ref="emoji.openmoji",sha256=OPENMOJI_FONT,faceIndex=0)
    verified(roboto,ROBOTO,64_000_000);blob=verified(emoji,OPENMOJI_FONT,64_000_000)
    entries=json.loads(verified(catalog,OPENMOJI_CATALOG,8_000_000))
    write(out/"manifest.json",[dict(identity=ref,path=str(roboto.resolve())),dict(identity=er,path=str(emoji.resolve()),catalog=str(catalog.resolve()))])
    s=dict(kind="text",value="Aa 0123")
    requests=[
        ("axis-strip","variation.axis-strip",dict(font=ref,sample=s,x=dict(tag="wght",values=[100,300,400,700,900]),fixed=[dict(tag="wdth",value=87.5)]),dict(emSize=74)),
        ("axis-matrix","variation.axis-matrix",dict(font=ref,sample=s,x=dict(tag="wdth",values=[75,87.5,100]),y=dict(tag="wght",values=[100,400,900])),dict(emSize=54)),
        ("named-instances","variation.named-instances",dict(font=ref,sample=s,instances=[0,3,7,9,13,17]),dict(emSize=64)),
    ]
    pages={(g,1):g for g in GROUPS}
    witnesses={"2764-FE0F","1F1E9-1F1EA","1F469-200D-1F4BB","1F44D-1F3FD","0031-FE0F-20E3"}
    for g in GROUPS:
        subset=[e for e in entries if e["group"]==g]
        for i,e in enumerate(subset):
            if "-".join(f"{ord(cp):04X}" for cp in e["emoji"]) in witnesses: pages.setdefault((g,i//24+1),f"{g}-page-{i//24+1}")
    for (g,page),name in pages.items():
        requests.append((name,"repertoire.emoji-atlas",dict(font=er,emojiGroup=g,emojiVersion="17.0.0"),dict(page=page,pageSize=24,columns=6,emSize=80)))
    validator=Draft202012Validator(json.loads((ROOT/"Schemas/request.schema.json").read_text()))
    ns={"s":"http://www.w3.org/2000/svg"}
    mapped=Counter(); variations=[]; seen_sequences=set(); bad=0
    for name,p,d,props in requests:
        request=dict(profile="typography."+p,data=d,properties=props)
        validator.validate(request)
        for invalid in ({**request,"data":{}},{**request,"properties":{"unknown":True}},{**request,"unexpected":1}):
            assert not validator.is_valid(invalid);bad+=1
        src=out/(name+".request.json");write(src,request)
        target=out/name;paths=prepare(src,out/"manifest.json",target)
        sp=json.loads(paths[0].read_text())
        if p.startswith("variation"):
            v=sp["variation"];advances=[]
            for r in v["runs"]:
                coords={c["tag"]:c["value"] for c in r["coordinates"]}
                with TTFont(roboto) as f:
                    instance=instantiateVariableFont(f,coords,inplace=True)
                    gs=instance.getGlyphSet()
                    for glyph in r["run"]["glyphs"]:
                        name2=instance.getGlyphName(glyph["glyphID"])
                        bounds=outline(gs,name2)["bounds"]
                        if bounds is not None:
                            assert glyph["bounds"] is not None
                            assert all(abs(bounds[b]-glyph["bounds"][b])<=2.1 for b in bounds),(coords,name2,bounds,glyph["bounds"])
                    advances.append(sum(g["xAdvance"] for g in r["run"]["glyphs"]))
            assert len(set(advances))>1
            variations.append(dict(profile=p,runs=len(v["runs"]),advanceRange=[min(advances),max(advances)]))
            wanted=sum(bool(g["outline"]) for r in v["runs"] for g in r["run"]["glyphs"])
        else:
            e=sp["emoji"];wanted=sum(len(e2["layers"]) for e2 in e["entries"])
            subset=[r for r in entries if r["group"]==e["group"]]
            expected=subset[(e["page"]-1)*e["pageSize"]:e["page"]*e["pageSize"]]
            assert e["total"]==len(subset)
            for actual,record in zip(e["entries"],expected):
                assert actual["sequence"]==[f"U+{ord(cp):04X}" for cp in record["emoji"]]
                if actual["glyphID"] is not None:
                    mapped[e["group"]]+=1;seen_sequences.add("-".join(f"{ord(cp):04X}" for cp in record["emoji"]))
            assert wanted>0
        if native:
            svg=out/(name+".svg")
            subprocess.run([str(ROOT/".build/debug/typography-atlas"),"--plain",str(target/"request.json"),str(svg),*map(str,paths)],check=True)
            tree=ET.parse(svg)
            paths_svg=tree.findall(".//s:path",ns)
            assert len(paths_svg)==wanted,(name,len(paths_svg),wanted)
            if p.startswith("variation"):
                assert all(x.attrib["fill"]=="#192e3d" for x in paths_svg)
                if p=="variation.axis-matrix":
                    labels=[t.text or "" for t in tree.findall(".//s:text",ns)]
                    assert "wdth 87.5 · wght 400" in labels,labels
                    assert not any("…" in t for t in labels),labels
            else:
                assert len({x.attrib["fill"] for x in paths_svg})>1
                assert "CC BY-SA 4.0" in svg.read_text()
                titles={t.text for t in tree.findall(".//s:g/s:title",ns)}
                assert titles=={e2["label"]+" — "+" ".join(e2["sequence"]) for e2 in e["entries"]}
        # Invalid semantic variation requests must fail before snapshot or at native dispatch.
        if p=="variation.axis-matrix":
            for bad_data in ({**d,"y":d["x"]},{**d,"x":{"tag":"wdth","values":[75,101]}}):
                rejected=out/f"invalid-{bad}.request.json";write(rejected,{**request,"data":bad_data})
                try: prepare(rejected,out/"manifest.json",out/"invalid")
                except ValueError:bad+=1
                else:raise AssertionError("Invalid coordinates admitted")
    assert set(mapped)==set(GROUPS)
    assert witnesses<=seen_sequences
    # Complete catalogue sequence admission, independent of atlas paging; not a pixel-golden claim.
    all_supported=Counter(); all_counts=Counter()
    hb=HarfBuzz()
    with TTFont(emoji) as f:
        gs=f.getGlyphSet()
        for e in entries:
            if e["group"] not in GROUPS:continue
            all_counts[e["group"]]+=1
            text=e["emoji"]
            if color_glyph(hb,blob,f,gs,text):all_supported[e["group"]]+=1
    assert sum(all_counts.values())==3944
    assert all_supported==all_counts
    write(out/"qualification.json",dict(profiles=25,ty04=variations,ty05=dict(groupCounts=all_counts,colorSequenceCounts=all_supported,
        renderedPageMapped=mapped,renderedWitnesses=sorted(seen_sequences & witnesses),pages=len(pages)),
        schemaOrSemanticRejections=bad,nativeSVGs=len(requests) if native else 0,sourceHashes=[ROBOTO,OPENMOJI_FONT,OPENMOJI_CATALOG]))
    print((out/"qualification.json").read_text())

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("roboto",type=Path);p.add_argument("emoji",type=Path);p.add_argument("catalog",type=Path);p.add_argument("--out",type=Path,required=True);p.add_argument("--native",action="store_true");a=p.parse_args()
    qualify(a.roboto,a.emoji,a.catalog,a.out,a.native)
