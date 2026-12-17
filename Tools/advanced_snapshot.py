"""TY04/05 host preparation: exact fvar instances + explicit COLRv0 palette layers.
No OS font selection, synthetic weights, text fallback, or external network access.
"""
import ctypes, hashlib, io, json, math
from fontTools.ttLib import TTFont
from fontTools import __version__ as fonttools_version
from fontTools.pens.boundsPen import BoundsPen
from extract_outline_snapshot import OutlinePen, extract
from shape_runs import HarfBuzz, resolve

OPENMOJI_FONT = "8376fee074649ece235faba0d157d851f3d93632f0540ad1165feba1aba9ba37"
OPENMOJI_CATALOG = "ab181dd523021dfbe2b98a13d96ab384b7b3014d17815261bc267fb39d9a211b"
GROUPS = ["smileys-emotion","people-body","animals-nature","food-drink","travel-places","activities","objects","symbols","flags"]

def outline(gs, name):
    g=gs[name]; pen,bp=OutlinePen(gs),BoundsPen(gs)
    g.draw(pen); g.draw(bp)
    bounds=None if bp.bounds is None else dict(zip(("minX","minY","maxX","maxY"),map(float,bp.bounds)))
    if len(pen.commands)>8192: raise ValueError("Individual outline budget")
    return dict(bounds=bounds,outline=pen.commands)

def verified(path,digest,limit):
    if path.stat().st_size>limit: raise ValueError("Resource too large")
    blob=path.read_bytes()
    if hashlib.sha256(blob).hexdigest()!=digest: raise ValueError("Exact source digest mismatch")
    return blob

def variation_snapshot(path, identity, request):
    data=request["data"]; profile=request["profile"]
    base=extract(path,identity["sha256"],identity["ref"],identity["faceIndex"],[])
    blob=verified(path,identity["sha256"],64_000_000)
    face=identity["faceIndex"]
    with TTFont(io.BytesIO(blob),fontNumber=face) as font:
        if "fvar" not in font: raise ValueError("Not a variable font")
        axes=[dict(tag=a.axisTag,name=font["name"].getDebugName(a.axisNameID),minimum=a.minValue,
                   defaultValue=a.defaultValue,maximum=a.maxValue) for a in sorted(font["fvar"].axes,key=lambda a:a.axisTag)]
        def coords(selection):
            tags=[c["tag"] for c in selection]
            if len(set(tags))!=len(tags) or not set(tags)<={a["tag"] for a in axes}: raise ValueError("Unknown or duplicate axis")
            values={c["tag"]:c["value"] for c in selection}
            result=[]
            for a in axes:
                v=values.get(a["tag"],a["defaultValue"])
                if not math.isfinite(v) or not a["minimum"]<=v<=a["maximum"] or ctypes.c_float(v).value!=v: raise ValueError("Axis range/precision")
                result.append(dict(tag=a["tag"],value=v))
            return result
        instances=[dict(index=i,name=font["name"].getDebugName(ins.subfamilyNameID),
                        coordinates=coords([dict(tag=k,value=v) for k,v in ins.coordinates.items()]))
                   for i,ins in enumerate(font["fvar"].instances)]
        fixed=data.get("fixed",[])
        if profile.endswith("named-instances"):
            ids=data.get("instances",list(range(len(instances))))
            if not 1<=len(ids)<=32 or len(set(ids))!=len(ids) or not all(0<=i<len(instances) for i in ids):raise ValueError("Named instance selection")
            selections=[instances[i]["coordinates"] for i in ids]
        elif profile.endswith("axis-matrix"):
            x,y=data["x"],data["y"]
            selections=[coords(fixed+[dict(tag=x["tag"],value=xx),dict(tag=y["tag"],value=yy)]) for yy in y["values"] for xx in x["values"]]
        else:
            x=data["x"];selections=[coords(fixed+[dict(tag=x["tag"],value=v)]) for v in x["values"]]
        key=resolve(data["sample"])
        if len(key["text"].encode())>96:raise ValueError("Variable sample too long")
        hb=HarfBuzz();order=font.getGlyphOrder()
        runs=[];total=0
        for c in selections:
            if any(r["coordinates"]==c for r in runs):continue
            gs=font.getGlyphSet(location={v["tag"]:v["value"] for v in c})
            glyphs=hb.shape(blob,face,font["head"].unitsPerEm,key,variations=c)
            for g in glyphs:
                g.update(outline(gs,order[g["glyphID"]]))
                total+=len(g["outline"])
                if total>100_000:raise ValueError("Variable outline budget")
            runs.append(dict(coordinates=c,run=dict(key=key,backend=f"HarfBuzz {hb.version} / FontTools {fonttools_version}",glyphs=glyphs)))
        base.update(version=5,variation=dict(axes=axes,instances=instances,runs=runs))
        return base

def color_glyph(hb, blob, font, gs, text):
    """Preserve exact Unicode text. Admit one COLR glyph plus only verified
    zero-advance, zero-ink glyphs for explicit emoji variation selectors."""
    shaped=hb.shape(blob,0,font["head"].unitsPerEm,dict(text=text,script="Zyyy",language="en"),allow_missing=True)
    order=font.getGlyphOrder(); colors=font["COLR"].ColorLayers
    visible=[]; inert=0
    for g in shaped:
        gid=g["glyphID"]
        if not gid: return 0
        name=order[gid]
        if name in colors:
            visible.append(g)
        elif all(g[k]==0 for k in ("xAdvance","yAdvance","xOffset","yOffset")) and outline(gs,name)["bounds"] is None:
            inert+=1
        else:return 0
    if len(visible)!=1 or inert>text.count(chr(0xfe0f)) or visible[0]["xOffset"]!=0 or visible[0]["yOffset"]!=0:return 0
    return visible[0]["glyphID"]

def emoji_snapshot(path,identity,request,catalog_path):
    if identity["sha256"]!=OPENMOJI_FONT or identity["faceIndex"]!=0: raise ValueError("Expected pinned OpenMoji COLRv0 font")
    blob=verified(path,OPENMOJI_FONT,64_000_000)
    catalog=json.loads(verified(catalog_path,OPENMOJI_CATALOG,8_000_000))
    d,p=request["data"],request["properties"]
    group=d["emojiGroup"]; page=p.get("page",1); size=p.get("pageSize",24)
    if group not in GROUPS or d["emojiVersion"]!="17.0.0":raise ValueError("Expected OpenMoji 17 catalogue")
    selection=[item for item in catalog if item["group"]==group]
    start=(page-1)*size
    if not 0<=start<len(selection):raise ValueError("Emoji page outside catalogue")
    entries=[];total=0;hb=HarfBuzz()
    with TTFont(io.BytesIO(blob)) as font:
        if font["COLR"].version!=0:raise ValueError("COLRv0 required")
        order=font.getGlyphOrder();gs=font.getGlyphSet();palette=font["CPAL"].palettes[0];upm=font["head"].unitsPerEm
        for item in selection[start:start+size]:
            text=item["emoji"];cps=list(map(ord,text))
            gid=color_glyph(hb,blob,font,gs,text)
            layers=[]
            if gid and order[gid] in font["COLR"].ColorLayers:
                for layer in font["COLR"].ColorLayers[order[gid]]:
                    c=palette[layer.colorID] if layer.colorID!=0xffff else None
                    geometry=outline(gs,layer.name)
                    if geometry["bounds"] is None:continue
                    layers.append(dict(rgba=[c.red,c.green,c.blue,c.alpha] if c is not None else [0,0,0,255],**geometry))
                    total+=len(geometry["outline"])
                    if total>100_000:raise ValueError("Color outline budget")
            entries.append(dict(sequence=[f"U+{cp:04X}" for cp in cps],label=item["annotation"],glyphID=gid if layers else None,layers=layers))
        return dict(version=6,identity=identity,family=font["name"].getBestFamilyName(),style=font["name"].getBestSubFamilyName() or "",
                    unitsPerEm=upm,ascender=font["hhea"].ascent,descender=font["hhea"].descent,inspectedScalars=[],glyphs=[],
                    emoji=dict(group=group,version="17.0.0",page=page,pageSize=size,total=len(selection),entries=entries))
