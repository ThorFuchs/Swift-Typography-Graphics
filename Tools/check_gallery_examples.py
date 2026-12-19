"""Check shared gallery JSON and optionally run the existing native study pipeline."""
import argparse
import hashlib
import json
from pathlib import Path
from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parents[1]
FACES = {
    "source-sans-3": ("sans.source", "SourceSans3/SourceSans3-Regular.otf"),
    "cascadia-mono": ("mono.default", "CascadiaMono/CascadiaMono-Regular.otf"),
}
PROFILES = {"anatomy": "typography.geometry.glyph-anatomy", "grid": "typography.repertoire.glyph-grid"}


def check():
    validator = Draft202012Validator(json.loads((ROOT / "Schemas/request.schema.json").read_text()))
    projections, examples, identities = {}, [], set()
    for family, (selector, relative) in FACES.items():
        identity = None
        for column, profile in PROFILES.items():
            path = ROOT / "Examples/Galleries" / f"{family}-{column}.typography.json"
            request = json.loads(path.read_text())
            validator.validate(request)
            face = request["data"].pop("font")
            if request["profile"] != profile or face["ref"] != selector or face["faceIndex"] != 0:
                raise ValueError(f"Unexpected profile or face in {path.name}")
            if identity is not None and face != identity:
                raise ValueError(f"Face changed across profiles for {family}")
            identity = face
            if projections.setdefault(column, request) != request:
                raise ValueError(f"Changing the font changed the {column} projection")
            examples.append((path, face, relative))
        identities.add(identity["sha256"])
    if len(identities) != len(FACES) or projections["anatomy"]["data"]["glyph"] not in projections["grid"]["data"]["scalars"]:
        raise ValueError("Expected distinct faces and a shared anatomy scalar")
    return examples


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--render", type=Path, metavar="FONT_ROOT")
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    if bool(args.render) != bool(args.out):
        parser.error("--render and --out are used together")
    rows = check()
    print(f"Validated {len(rows)} gallery requests")
    if args.render:
        from prepare_request import prepare
        args.out.mkdir(parents=True, exist_ok=False)
        for path, face, relative in rows:
            font = (args.render / relative).resolve()
            if hashlib.sha256(font.read_bytes()).hexdigest() != face["sha256"]:
                raise ValueError(f"Unexpected bytes for {font.name}")
            manifest = args.out / (path.stem + ".manifest.json")
            manifest.write_text(json.dumps([{"identity": face, "path": str(font)}]))
            prepare(path, manifest, args.out / path.stem, native=True)
