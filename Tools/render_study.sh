#!/usr/bin/env bash
set -euo pipefail
test "$#" -eq 1 || { echo "usage: bash Tools/render_study.sh STUDY-DIRECTORY" >&2; exit 2; }
dir=$1
for name in font-card alphabet numerals glyph-grid family-grid glyph-anatomy; do
  swift run typography-atlas "$dir/$name.request.json" "$dir/$name.svg" "$dir/font-a.json" "$dir/font-b.json"
done
