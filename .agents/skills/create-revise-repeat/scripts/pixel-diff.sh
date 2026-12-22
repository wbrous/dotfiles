#!/usr/bin/env bash
# pixel-diff.sh BASELINE_DIR CANDIDATE_DIR [OUT_DIR]
# Compares same-named PNG screenshots. Prints one line per difference:
#   MISSING name            in the baseline but not in the candidate
#   NEW name                only in the candidate
#   SIZE name AxB -> CxD    page dimensions changed
#   DIFF name pixels=N box=WxH+X+Y
# With OUT_DIR, also writes a side-by-side image (baseline | candidate) of each SIZE and DIFF.
# NOISE (default 5) is the most differing pixels treated as antialiasing noise.
# Exit status: 0 no differences, 1 differences, 2 bad usage or a comparison that failed.
set -euo pipefail

[[ $# -ge 2 && -d $1 && -d $2 ]] || { echo "usage: $0 BASELINE_DIR CANDIDATE_DIR [OUT_DIR]" >&2; exit 2; }
base=$1 cand=$2 out=${3:-}
noise=${NOISE:-5}
[[ -z $out ]] || mkdir -p "$out"
shopt -s nullglob
found=0

sheet() { [[ -z $out ]] || magick "$base/$1" "$cand/$1" -background '#f0f' -gravity north -splice 0x0 +append "$out/$1"; }

for file in "$base"/*.png; do
  name=${file##*/}
  if [[ ! -f $cand/$name ]]; then echo "MISSING $name"; found=1; continue; fi
  a=$(magick identify -format '%wx%h' "$file") || exit 2
  b=$(magick identify -format '%wx%h' "$cand/$name") || exit 2
  if [[ $a != "$b" ]]; then echo "SIZE $name $a -> $b"; found=1; sheet "$name"; continue; fi
  # compare exits 1 for "images differ" and 2 for an error; the count goes to stderr.
  status=0
  metric=$(magick compare -metric AE "$file" "$cand/$name" null: 2>&1) || status=$?
  ((status <= 1)) || { echo "compare failed for $name: $metric" >&2; exit 2; }
  pixels=$(awk '{printf "%.0f", $1}' <<<"$metric")
  if ((pixels > noise)); then
    box=$(magick "$file" "$cand/$name" -compose difference -composite -threshold 0 -format '%@' info:)
    echo "DIFF $name pixels=$pixels box=$box"
    found=1
    sheet "$name"
  fi
done
for file in "$cand"/*.png; do
  [[ -f $base/${file##*/} ]] || { echo "NEW ${file##*/}"; found=1; }
done
exit "$found"
