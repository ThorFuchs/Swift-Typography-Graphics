#!/usr/bin/env python3
"""Resolve a TY01 request against caller-supplied exact font files and prepare
a portable proof bundle. Optional native rendering calls the Swift executable."""
import argparse, json, subprocess
from pathlib import Path
from jsonschema import Draft202012Validator
from extract_outline_snapshot import extract
from make_study import write
from shape_runs import resolve, study_samples, TRIALS
from advanced_snapshot import variation_snapshot, emoji_snapshot
ROOT=Path(__file__).resolve().parents[1]
UCD=json.loads((ROOT/"Catalog/unicode-repertoire.json").read_text())
BLOCKS={b["id"]:b for b in UCD["blocks"]}
def page_scalars(block,page=1,rows=8):
    b=BLOCKS[block]; first=b["first"]+(page-1)*rows*16
    if first>b["last"]:raise ValueError("Atlas page does not exist")
    last=min(b["last"],first+rows*16-1)
    return [f"U+{cp:04X}" for lo,hi in b["eligible"] for cp in range(max(first,lo),min(last,hi)+1)]

def identity(ref):return (ref["ref"],ref["sha256"],ref["faceIndex"])
def preset(value):return {"kind":"preset","value":value}
def needed(request):
    d=request["data"]; profile=request["profile"]
    jobs={}
    def add(ref,scalars=(),samples=(),blocks=()):
        job=jobs.setdefault(identity(ref),{"ref":ref,"scalars":[],"samples":[],"blocks":[]})
        for scalar in scalars:
            if scalar not in job["scalars"]:job["scalars"].append(scalar)
        for block in blocks:
            if block not in job["blocks"]:job["blocks"].append(block)
        for sample in samples:
            if not any(resolve(sample)==resolve(s) for s in job["samples"]):job["samples"].append(sample)
    if profile.startswith("typography.variation.") or profile=="typography.repertoire.emoji-atlas":
        add(d["font"])
    elif profile in TRIALS or profile=="typography.shaping.feature-proof":
        add(d["font"],samples=study_samples(request))
    elif profile=="typography.geometry.spacing":
        add(d["font"],scalars=d["scalars"])
    elif profile=="typography.comparison.type-scale":
        for role in d["roles"]:add(role["font"],samples=[role["sample"]])
    elif profile=="typography.repertoire.unicode-block":
        p=request["properties"];add(d["font"],scalars=page_scalars(d["block"],p.get("page",1),p.get("rowsPerPage",8)))
    elif profile=="typography.repertoire.coverage-matrix":
        for ref in d["fonts"]:add(ref,blocks=d["blocks"])
    elif profile=="typography.geometry.proportions":
        for ref in d["fonts"]:add(ref,scalars=[d["glyph"]])
    elif profile=="typography.repertoire.glyph-grid" and "probe" in d:
        add(d["font"],scalars=UCD["probes"][d["probe"]])
    elif "fonts" in d:
        for ref in d["fonts"]:add(ref,scalars=d.get("scalars",[]),samples=[d["sample"]] if "sample" in d else [])
    elif profile in ("typography.geometry.glyph-anatomy","typography.geometry.outline-points"):add(d["font"],scalars=[d["glyph"]])
    elif profile in ("typography.identity.pangram","typography.comparison.waterfall") or "sample" in d:
        add(d["font"],samples=[d.get("sample",preset("sample.pangram.en"))])
    else:
        defaults={"typography.identity.font-card":[65,97,71,103],"typography.identity.alphabet":[*range(65,91),*range(97,123)],
                  "typography.identity.numerals":[*range(48,58)]}
        add(d["font"],scalars=d.get("scalars",[f"U+{x:04X}" for x in defaults.get(profile,[])]))
    return jobs

def prepare(request_path,manifest_path,out,native=False):
    request=json.loads(request_path.read_text())
    Draft202012Validator(json.loads((ROOT/"Schemas/request.schema.json").read_text())).validate(request)
    manifest=json.loads(manifest_path.read_text())
    if not isinstance(manifest,list) or not 1<=len(manifest)<=32:raise ValueError("Expected 1...32 explicit font files")
    sources={}; catalogs={}
    for entry in manifest:
        if set(entry) not in ({"identity","path"},{"identity","path","catalog"}) or set(entry["identity"])!={"ref","sha256","faceIndex"}:raise ValueError("Invalid source manifest entry")
        k=identity(entry["identity"])
        if k in sources:raise ValueError("Duplicate font identity")
        sources[k]=(manifest_path.parent/entry["path"]).resolve()
        if "catalog" in entry:catalogs[k]=(manifest_path.parent/entry["catalog"]).resolve()
    jobs=needed(request)
    missing=set(jobs)-set(sources)
    if missing:raise ValueError("Missing exact font source identities: "+str(missing))
    snapshots=[]
    for k,j in jobs.items():
        if request["profile"].startswith("typography.variation."):
            snapshots.append(variation_snapshot(sources[k],j["ref"],request))
        elif request["profile"]=="typography.repertoire.emoji-atlas":
            if k not in catalogs:raise ValueError("Expected exact OpenMoji catalogue path in font manifest")
            snapshots.append(emoji_snapshot(sources[k],j["ref"],request,catalogs[k]))
        else:
            snapshots.append(extract(sources[k],k[1],k[0],k[2],j["scalars"],j["samples"],j["blocks"]))
    out.mkdir(parents=True,exist_ok=False)
    write(out/"request.json",request)
    paths=[]
    for i,sp in enumerate(snapshots):
        path=out/f"font-{i+1}.json";write(path,sp);paths.append(path)
    if native:
        subprocess.run(["swift","run","typography-atlas",str((out/"request.json").resolve()),
                        str((out/"specimen.svg").resolve()),*[str(p.resolve()) for p in paths]],cwd=ROOT,check=True)
    print(f"Prepared {len(paths)} exact font snapshots for {request['profile']}")
    return paths
if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("request",type=Path);p.add_argument("font_manifest",type=Path);p.add_argument("--out",type=Path,required=True)
    p.add_argument("--native",action="store_true");a=p.parse_args()
    prepare(a.request,a.font_manifest,a.out,a.native)
