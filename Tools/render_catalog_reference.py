"""Draw Examples/Catalog from FontTools/HarfBuzz snapshots, the independent witness of the native provider.

FONT_ROOT is Sources/Fonts/Resources/Fonts of Swift-Fonts. Faces are found by their SHA-256.
Build the renderer first (`swift build --product typography-atlas`) and pass its path.
"""
import argparse
import hashlib
import json
import subprocess
import tempfile
from pathlib import Path
from prepare_request import ROOT, needed, prepare

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("font_root", type=Path)
    parser.add_argument("--atlas", type=Path, required=True, help="the typography-atlas executable")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    fonts = {}
    for folder in ("SourceSans3", "CascadiaMono"):
        for path in sorted((args.font_root / folder).glob("*.otf")):
            fonts[hashlib.sha256(path.read_bytes()).hexdigest()] = path.resolve()
    catalog = ROOT / "Examples/Catalog"
    files = [example["file"] for kind in json.loads((catalog / "catalog.json").read_text())["types"] for example in kind["examples"]]
    args.out.mkdir(parents=True, exist_ok=False)
    for file in files:
        target = args.out / file.replace(".typography.json", ".svg")
        target.parent.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory() as scratch:
            manifest, study = Path(scratch) / "fonts.json", Path(scratch) / "study"
            faces = [job["ref"] for job in needed(json.loads((catalog / file).read_text())).values()]
            manifest.write_text(json.dumps([{"identity": face, "path": str(fonts[face["sha256"]])} for face in faces]))
            snapshots = prepare(catalog / file, manifest, study)
            subprocess.run([args.atlas, study / "request.json", target.resolve(), *snapshots], check=True)
    print(f"{len(files)} reference drawings")
