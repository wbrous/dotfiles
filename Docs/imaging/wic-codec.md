# wic codec (~/Downloads/wic-codec)

Own-design codec: `wic.c` lossless (context mixing + NLMS), `lossy.c` perceptual DCT with an in-encoder SSIMULACRA2-style closed loop, `main.c` CLI (libpng + container WIC4). README in the folder has usage.

## Perceptual metric tooling on this machine
**Symptom**: no butteraugli/ssimulacra2 binary, `cjxl`/`djxl` exist in /usr/bin (libjxl 0.13).
**Fix**: `pip install` the pure-python `ssimulacra2` wheel (venv /tmp/v). Its `compute_ssimulacra2(path_a, path_b)` takes FILE PATHS (not arrays), ~3 s per 2 MP pair. Emulate viewing distance by downscaling both images to <= 60 px/degree first: ppd = longer_side_px / (2*atan(size_in/2/dist_in) in degrees). A C port of the same algorithm sits in `lossy.c` (matches python within ~0.5 points, 0.15 s for 2.7 MP on 24 cores).

## Determinism
The entropy coders are integer-only, so `-march=native` gives byte-identical streams. The NLMS predictors use float `+ - * /`; compile with `-ffp-contract=off` (never `-ffast-math`) so encode and decode agree on any CPU. Decode needs the exact same source revision: stream format changes silently break old .wic files.

## Lossy tuning results (equal SSIMULACRA2 target, bytes are the objective)
- A closed loop (bisection on a global step scale per block size 8/16) beats any fixed scale by far; images differ by +-3 SSIM2 points at the same scale.
- +1 SSIM2 point near 90 costs ~10% bytes; 0.7 factor = target 91 (python scorer reads ~90).
- Coordinate-descent over ~15 parameters gave -19% bytes. What the metric preferred: nearly no block masking, finer chroma than the classic CSF (chroma half-point 9 cpd), CSF exponent 0.78, dead-zone 0, oblique boost 0.35. Pruning isolated +-1 coefficients: +4.8% worse. Block size 32: no gain even on smooth photos.
- Entropy side saturated: APM stage, extra contexts, counter limits changed <0.3%. Signs are ~30% of the bytes and incompressible.

## Dead ends (do not retry blindly)
- Near-lossless DPCM in the lossless engine: the modular colour differencing (R-G+128 mod 256) wraps at 0/255 (error 255); raw planes are bounded but ~2x bigger on UI graphics. Would need closed-loop cross-plane differencing.
- Bounded-error "flattening" before lossless: only ~2% on a UI screenshot.
- Graphics/icons: lossless is usually smaller than the DCT stream at any factor, the encoder falls back to lossless automatically.

## Lossless engine notes
Per-image search over 9 transforms x stage-2 flag (level 1, caps at 12 parallel jobs, ~400 MB each); level 0 tries the two G-base orders. Parameter sweeps (LR, NMU, APMR, LIM) are flat within +-0.1%; bigger hashed tables (HB 24) give -0.12% for 4x memory.
