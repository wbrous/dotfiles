# Wallpapers

Recoloring flag wallpapers.

## Recoloring flat-stripe flags in an anime wallpaper (e.g. trans → bi)

**Symptom:** Replace a flat-stripe flag's colors, including matching stripes on clothing.

**Cause:** Pure color-distance masks bleed onto same-colored clothing; per-channel percentage maps destroy shading. Position-dependent band/silhouette masks are required.

**Fix — setup:** no PIL/numpy by default: `python3 -m venv /tmp/bi && /tmp/bi/bin/pip install -q numpy pillow scipy opencv-python-headless`. Never issue the script-writing call and a `read` of its output image in the same parallel batch (read races the write); make crops in one call, read in the next.

**Fix — procedure:**
1. Stripe bounds: print color changes down a column far from the character (x~100). (Original flag was 5×114px; bi is 2:1:2 = 228/114/228. Bi hexes: magenta D60270, purple 9B4F96, blue 0038A8.)
2. Background: per-row original = column x=100. Core = pixels dist<6 to row color; flood-label (`scipy.ndimage.label`), keep components touching BOTH edge strips (seed both sides). Soft-blend only within 3px dilation.
3. Clothing mask: HSV hue (blue h170-225, pink h>330|<15, white low-S high-V), keep big components, close+fill holes, dilate 3px (includes the pale rim highlight that fails the hue test), propagate band id to unclassified pixels by nearest classified pixel (≤10px). Assign each band by centroid y.
4. Clothing transfer = ONE scalar per pixel: s = Y/Y_band_base. s≤1: new = target×s. s>1: new = target + (255-target)×clip((s-1)/(smax-1)). Median-blur s lightly. Clamp smax≥1.35 or the near-white band (Y~249) speckles. FAILED alternatives (don't retry): Lab chroma scaling (grey/brown); per-channel three-anchor map (rim turns yellow/mint as R,G saturate while B stays).
5. Character-edge fringe: build a GEOMETRIC silhouette, not hue tests (skin highlight ≈ old cream stripe; color masks paint purple into skin). Dark lineart (Y<110/120) in a window, close (k~7-9 ellipse), fill holes, label, take component with a known interior point. Inside: restore ORIGINAL pixels; ≤4px ring outside: repaint `new_row_color × a`, a = projection of original onto old row color. Hand outline has gaps — union a dedicated hand silhouette. Exclude blue-hue (cuff) pixels, dilated 2px, from the hand restore or the cuff pastes back with a seam.
6. Final sweep: outside (character|hand) silhouette, inside exact flag rows, differing from new row color by >6 → repaint `new_row×a`. Clip to exact rows (padding draws a stray line).
7. Tiny enclosed old-stripe pockets: box-scoped recolor with reddish test; 1px seams between old stripes are blends t·A+(1-t)·B — rebuild with new colors the same way.

Verify with 4-8× NEAREST side-by-sides (original|result) of both shoulder tops, sleeve edge, hand, cuff — flaws hide at full-frame scale. Stop chasing <10 residual px at 2560x1440. "Map every old flag color to bi by percentage" was TESTED and FAILS (5-band pattern, repaints skin/face/legs pink, background purple). PhotoCraft `select.colorRange` is the same color-only selection — adds nothing; don't touch the live GUI.

_Migrated from: recolor-flag-stripes-in-anime-wallpaper_
