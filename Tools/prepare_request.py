#!/usr/bin/env python3
"""Resolve a TY01 request against caller-supplied exact font files and prepare
a portable proof bundle. Optional native rendering calls the Swift executable."""
import argparse, json, subprocess
from pathlib import Path
from jsonschema import Draft202012Validator
from extract_outline_snapshot import extract
from make_study import write
from shape_runs import resolve
ROOT=Path(__file__).resolve().parents[1]
def identity(ref):return (ref["ref"],ref["sha256"],ref["faceIndex"])
def preset(value):return {"kind":"preset","value":value}
def needed(request):
    d=request["data"]; profile=request["profile"]
    jobs={}
    def add(ref,scalars=(),samples=()):
        job=jobs.setdefault(identity(ref),{"ref":ref,"scalars":[],"samples":[]})
        for scalar in scalars:
            if scalar not in job["scalars"]:job["scalars"].append(scalar)
        for sample in samples:
            if not any(resolve(sample)==resolve(s) for s in job["samples"]):job["samples"].append(sample)
    if profile=="typography.comparison.type-scale":
        for role in d["roles"]:add(role["font"],samples=[role["sample"]])
    elif "fonts" in d:
        for ref in d["fonts"]:add(ref,scalars=d.get("scalars",[]),samples=[d["sample"]] if "sample" in d else [])
    elif profile=="typography.geometry.glyph-anatomy":add(d["font"],scalars=[d["glyph"]])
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
    sources={}
    for entry in manifest:
        if set(entry)!={"identity","path"} or set(entry["identity"])!={"ref","sha256","faceIndex"}:raise ValueError("Invalid source manifest entry")
        k=identity(entry["identity"])
        if k in sources:raise ValueError("Duplicate font identity")
        sources[k]=(manifest_path.parent/entry["path"]).resolve()
    jobs=needed(request)
    missing=set(jobs)-set(sources)
    if missing:raise ValueError("Missing exact font source identities: "+str(missing))
    snapshots=[]
    for k,j in jobs.items():
        snapshots.append(extract(sources[k],k[1],k[0],k[2],j["scalars"],j["samples"]))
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
