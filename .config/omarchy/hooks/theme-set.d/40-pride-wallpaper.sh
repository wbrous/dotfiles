#!/bin/bash
# Freshen the Pride theme's generated low-poly wallpaper, but only when that
# generated wallpaper is the one you picked.
#
# Omarchy runs this after every theme change with the theme slug in $1. It does
# nothing for any other theme, and nothing for Pride unless the background that
# Omarchy just applied is a generated one (zz-generated-*.png). If you last used
# one of Pride's other images, that image stays. To make Pride use the generated
# wallpaper, pick it once (e.g. `omarchy theme bg next`, or the background
# picker); it is then regenerated each time you come back to Pride.
#
# Generator: ~/.local/share/pride-wallpaper/pride-wallpaper (Rust; source in rs/)
# Output:           ~/.config/omarchy/backgrounds/pride/zz-generated-<time>.png
# (zz- sorts last, so the generated image is never Pride's default background.)
set -euo pipefail

[[ ${1:-} == "pride" ]] || exit 0

SRC="$HOME/.local/share/pride-wallpaper"
OUT_DIR="$HOME/.config/omarchy/backgrounds/pride"
CURRENT_LINK="$HOME/.local/state/omarchy/current/background"
REMEMBERED="$HOME/.local/state/omarchy/theme-backgrounds/pride"

is_generated() { [[ ${1##*/} == zz-generated-*.png ]]; }

# What Omarchy has just applied for Pride: the live link, which follows the
# remembered choice (or the next background when Pride is re-selected).
applied=$(readlink -f "$CURRENT_LINK" 2>/dev/null || true)
if ! is_generated "$applied"; then
  # The shell repoints the link after its crossfade, so it can lag a moment.
  # The remembered choice is written before the switch; accept either signal.
  remembered=$(cat "$REMEMBERED" 2>/dev/null || true)
  is_generated "$remembered" || exit 0
fi

mkdir -p "$OUT_DIR"

# Render, apply and prune in a detached process so the theme switch returns at
# once; the new wallpaper crossfades in a few seconds later.
generate() {
  # One generation at a time, so flipping themes quickly can't pile up renders.
  exec 9>"${XDG_RUNTIME_DIR:-/tmp}/pride-wallpaper.lock"
  flock -n 9 || exit 0

  local new="$OUT_DIR/zz-generated-$(date +%s%N).png"
  "$SRC/pride-wallpaper" "$new" >/dev/null

  # A new name each time gives the shell a clean crossfade instead of an
  # in-place swap of the file it is still showing.
  #
  # Delete the other generated files BEFORE switching, so no dead entry lingers
  # anywhere: when the switch happens, the new file is the only generated one
  # on disk (besides the theme's stock images).
  shopt -s nullglob
  local f
  for f in "$OUT_DIR"/zz-generated-*.png; do
    [[ $f == "$new" ]] || rm -f "$f"
  done

  # The old image is gone but fully decoded in the shell; the new wallpaper
  # renders from its own file, untouched by the delete.
  omarchy theme bg set "$new"
}

# Own session and no inherited stdio, so the hook runner never waits on it.
# Failures are logged for inspection rather than lost.
LOG="$HOME/.local/state/omarchy/pride-wallpaper.log"
mkdir -p "${LOG%/*}"
export SRC OUT_DIR
setsid bash -c "$(declare -f generate); generate" </dev/null >>"$LOG" 2>&1 &
disown
