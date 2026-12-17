#!/usr/bin/env bash
set -euo pipefail
test "$#" -eq 1 || { echo "usage: bash Tools/render_ty01_study.sh STUDY-DIRECTORY" >&2; exit 2; }
dir=$1
swift build
bin=$(swift build --show-bin-path)/typography-atlas
for name in font-card alphabet pangram numerals glyph-grid family-grid face-grid superfamily waterfall type-scale glyph-anatomy; do
  "$bin" "$dir/$name.request.json" "$dir/$name.svg" "$dir/font-a.json" "$dir/font-cut.json" "$dir/font-b.json"
done
