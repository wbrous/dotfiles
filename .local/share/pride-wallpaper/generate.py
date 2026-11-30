#!/usr/bin/env python3
"""Generate a 4K (3840x2160) bisexual-flag low-poly wallpaper: flat facets, hard edges.

Usage:
  generate.py OUT.png            # fresh random seed (different every run)
  generate.py OUT.png --seed N   # reproducible output for seed N

Contract:
  - `params_for_seed(seed)` deterministically derives the grid size, jitter and
    flag band edges from the seed, all within bounds that keep the result
    looking like the same wallpaper (a little different, never a different
    design). Same seed -> byte-identical image.
  - `build_points` returns jittered points covering the whole frame, including
    all four corners and points on every edge, so the Delaunay mesh tiles the
    frame exactly (asserted via triangle-area sum).
  - `flag_color(t, stops)` maps vertical position t in [0, 1] (0 = top) to the
    flag ramp: pink -> purple -> blue.
  - Every triangle is ONE flat color (flag color at its centroid, times a small
    per-facet lightness offset). No gradients, no blending.
  - The PNG is written to a temp file and renamed into place, so a reader (the
    Omarchy shell) never observes a half-written wallpaper.
"""
from __future__ import annotations

import argparse
import json
import os
import secrets
import subprocess
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.spatial import Delaunay


def parse_size(text: str) -> tuple[int, int]:
    """Parse 'WIDTHxHEIGHT' (e.g. '2880x1920') into positive pixel dimensions.

    Raises argparse.ArgumentTypeError on anything else, so a typo fails loudly.
    """
    try:
        w, h = (int(part) for part in text.lower().split("x"))
    except ValueError:
        raise argparse.ArgumentTypeError(f"size must look like 2880x1920, got {text!r}") from None
    if w <= 0 or h <= 0:
        raise argparse.ArgumentTypeError(f"size must be positive, got {text!r}")
    return w, h


def display_size() -> tuple[int, int]:
    """Native pixel size of the main display, read from Hyprland right now.

    "Main" is the first monitor Hyprland lists, which is the one Omarchy's own
    bar-colour script samples, so both agree. The size is the monitor's real
    pixel mode (scale does not matter: a wallpaper is drawn in physical
    pixels). A monitor rotated a quarter turn (transform 1, 3, 5 or 7) has its
    width and height swapped, because the wallpaper must match what the screen
    shows. When Hyprland cannot be asked (not running, no signature, no
    monitors) this falls back to 3840x2160 rather than failing, since a hook
    must always leave a usable wallpaper.
    """
    env = dict(os.environ)
    if "HYPRLAND_INSTANCE_SIGNATURE" not in env:
        runtime = Path(env.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "hypr"
        try:
            newest = max(runtime.iterdir(), key=lambda d: d.stat().st_mtime)
        except (OSError, ValueError):
            return FALLBACK_SIZE
        env["HYPRLAND_INSTANCE_SIGNATURE"] = newest.name
    try:
        out = subprocess.run(
            ["hyprctl", "monitors", "-j"], env=env, capture_output=True, text=True, timeout=5, check=True
        ).stdout
        monitor = json.loads(out)[0]
        width, height, transform = int(monitor["width"]), int(monitor["height"]), int(monitor["transform"])
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, IndexError):
        return FALLBACK_SIZE
    if width <= 0 or height <= 0:
        return FALLBACK_SIZE
    return (height, width) if transform % 2 == 1 else (width, height)


FALLBACK_SIZE = (3840, 2160)

PINK = (214, 2, 112)
HOT_PINK = (236, 24, 128)   # brighter pink, kept below the bar strip
PURPLE = (155, 79, 150)
SKY_BLUE = (36, 84, 196)    # lighter blue just under the purple band
BLUE = (0, 56, 168)
DEEP_BLUE = (0, 38, 140)    # darker blue toward the bottom edge

Stops = list[tuple[float, tuple[int, int, int]]]


@dataclass(frozen=True)
class Params:
    """Everything that shapes one wallpaper besides the per-point randomness."""

    width: int               # output size in pixels (the display's native size)
    height: int

    cols: int
    rows: int
    jitter: float            # fraction of a cell a point may move
    lightness_spread: float  # +- fraction of per-facet brightness shift
    light_strength: float    # +- fraction of brightness from facet orientation
    light_angle: float       # direction the light comes from, radians
    tilt: float              # band slope: how far a band edge drifts across the frame, as a fraction of H
    wave_amp: float          # amplitude of the band-edge ripple, as a fraction of H
    wave_cycles: float       # ripples across the frame width
    wave_phase: float
    clusters: int            # focal spots that get extra-dense small facets
    cluster_points: int      # extra points per focal spot
    stops: Stops


def params_for_seed(seed: int, width: int, height: int) -> Params:
    """Derive bounded, tasteful parameter variation from the seed.

    The grid scales with the display so facets are the same visual size on any
    screen and cells stay close to square at any aspect ratio: ~16.5 +- 1.5
    cells along the width (1.35x denser than before at 4K once clusters are
    added), with rows following from the aspect ratio. 3-5 focal clusters of
    18-30 extra points add small, dense facets (~450-650 triangles at 16:9).
    The pink->purple edge sits at 0.27-0.33 and purple->blue at 0.72-0.80,
    tilted up to +-0.05 of the height across the frame and rippled by up to
    0.02.
    """
    rng = np.random.default_rng(seed ^ 0x5EED)
    pink_end = float(rng.uniform(0.27, 0.33))
    blue_start = float(rng.uniform(0.72, 0.80))
    cols = int(rng.integers(15, 19))
    # Square-ish cells: pick rows so cell height ~ cell width, whatever the aspect.
    rows = max(4, round(cols * height / width))
    return Params(
        width=width,
        height=height,
        cols=cols,
        rows=rows,
        jitter=float(rng.uniform(0.36, 0.44)),
        lightness_spread=float(rng.uniform(0.025, 0.04)),
        light_strength=float(rng.uniform(0.10, 0.14)),
        light_angle=float(rng.uniform(np.deg2rad(200), np.deg2rad(250))),
        tilt=float(rng.uniform(-0.05, 0.05)),
        wave_amp=float(rng.uniform(0.008, 0.02)),
        wave_cycles=float(rng.uniform(1.0, 2.2)),
        wave_phase=float(rng.uniform(0, 2 * np.pi)),
        clusters=int(rng.integers(3, 6)),
        cluster_points=int(rng.integers(18, 31)),
        stops=[
            (0.00, PINK),
            (0.10, PINK),
            (pink_end * 0.6, HOT_PINK),
            (pink_end, PINK),
            ((pink_end + blue_start) / 2, PURPLE),
            (blue_start - 0.04, SKY_BLUE),
            (blue_start + 0.06, BLUE),
            (1.00, DEEP_BLUE),
        ],
    )


def band_position(x: float, y: float, p: Params) -> float:
    """Where (x, y) sits along the flag's top-to-bottom ramp, in [0, 1].

    The bands are not dead level: the position drifts by `tilt` (a fraction of
    the height) from the left edge to the right, and ripples gently, so band
    edges run at a slight angle like folds in cloth.
    """
    drift = p.tilt * (x / p.width - 0.5)
    ripple = p.wave_amp * np.sin(2 * np.pi * p.wave_cycles * x / p.width + p.wave_phase)
    return float(min(max(y / p.height + drift + ripple, 0.0), 1.0))


def height_field(x: np.ndarray, y: np.ndarray, p: Params) -> np.ndarray:
    """A smooth made-up terrain whose slopes decide how each facet catches the light.

    A few low-frequency sine ridges at seed-derived angles; units are arbitrary
    (only the slope direction and relative steepness matter).
    """
    h = np.zeros_like(x, dtype=float)
    for k in range(3):
        ang = p.light_angle * (k + 1) + p.wave_phase * (k + 2)
        freq = (1.3 + 0.9 * k) * 2 * np.pi / p.width
        h += np.sin((np.cos(ang) * x + np.sin(ang) * y) * freq + p.wave_phase * k) / (k + 1)
    return h * (p.width / 12)


def facet_light(q: np.ndarray, p: Params) -> float:
    """Brightness multiplier (about 1 +- light_strength) for one triangle.

    Lifts the triangle onto the height field, takes its plane normal, and
    compares it with the light direction: surfaces tilted toward the light get
    brighter, ones tilted away get darker. Neighbouring facets share vertices,
    so they light coherently and the surface reads as faceted relief.
    """
    z = height_field(q[:, 0], q[:, 1], p)
    v1 = np.array([q[1, 0] - q[0, 0], q[1, 1] - q[0, 1], z[1] - z[0]])
    v2 = np.array([q[2, 0] - q[0, 0], q[2, 1] - q[0, 1], z[2] - z[0]])
    n = np.cross(v1, v2)
    norm = np.linalg.norm(n)
    if norm == 0.0:
        return 1.0
    n = n / norm
    if n[2] < 0:
        n = -n
    light = np.array([np.cos(p.light_angle) * 0.6, np.sin(p.light_angle) * 0.6, 0.8])
    light = light / np.linalg.norm(light)
    flat = float(light[2])  # shade of a perfectly flat facet
    return 1.0 + p.light_strength * float(np.clip((n @ light - flat) / 0.5, -1.0, 1.0))


def flag_color(t: float, stops: Stops) -> np.ndarray:
    """Piecewise-linear interpolation of `stops` at t in [0, 1]. Returns float RGB."""
    assert 0.0 <= t <= 1.0, f"t out of range: {t}"
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            f = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
            return np.array(c0, float) * (1 - f) + np.array(c1, float) * f
    return np.array(stops[-1][1], float)


def build_points(seed: int, p: Params) -> np.ndarray:
    """Jittered grid plus dense focal clusters.

    The grid gives an even base of mid-size facets; each cluster adds a handful
    of points in a gaussian blob so a few spots break into small shards, like
    the busy areas of hand-made low-poly art. Border grid points stay on the
    border and cluster points stay strictly inside, so the frame is fully
    covered and no point lies outside it.
    """
    rng = np.random.default_rng(seed)
    cw, ch = p.width / p.cols, p.height / p.rows
    pts = []
    for r in range(p.rows + 1):
        for c in range(p.cols + 1):
            x, y = c * cw, r * ch
            if 0 < c < p.cols:
                x += rng.uniform(-p.jitter, p.jitter) * cw
            if 0 < r < p.rows:
                y += rng.uniform(-p.jitter, p.jitter) * ch
            pts.append((x, y))

    for _ in range(p.clusters):
        cx, cy = rng.uniform(0.1 * p.width, 0.9 * p.width), rng.uniform(0.12 * p.height, 0.9 * p.height)
        spread = rng.uniform(1.0, 1.8) * min(cw, ch)
        for _ in range(p.cluster_points):
            x = float(np.clip(rng.normal(cx, spread), 2, p.width - 2))
            y = float(np.clip(rng.normal(cy, spread), 2, p.height - 2))
            pts.append((x, y))
    return np.array(pts)


def srgb_luminance(rgb: tuple[float, float, float]) -> float:
    """WCAG relative luminance of an sRGB color given as 0-255 floats."""

    def lin(c: float) -> float:
        c /= 255.0
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = rgb
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)


def bar_light_text_ceiling(text_hex: str, dark_hex: str, margin: float) -> float:
    """Highest bar-strip luminance at which Omarchy still picks the LIGHT bar text.

    `omarchy-bar-text-color` compares WCAG contrast of the light text color and
    the dark theme background against the wallpaper strip's mean color and picks
    the winner. The two contrasts are equal at L* = sqrt((Lt+.05)(Ld+.05)) - .05;
    above it the bar flips to the dark color. `margin` (0-1) backs off from L*
    so rendering rounding cannot cross it.
    """

    def parse(h: str) -> tuple[float, float, float]:
        h = h.lstrip("#")
        return tuple(float(int(h[i : i + 2], 16)) for i in (0, 2, 4))  # type: ignore[return-value]

    lt, ld = srgb_luminance(parse(text_hex)), srgb_luminance(parse(dark_hex))
    crossover = ((lt + 0.05) * (ld + 0.05)) ** 0.5 - 0.05
    return crossover * (1.0 - margin)


def read_bar_colors() -> tuple[str, str]:
    """The active theme's (bar text, bar dark) colors, from its shell.toml.

    The bar's text is [bar] text; the dark alternative is the theme background.
    Falls back to the Pride theme's values when no theme state exists yet.
    """
    import tomllib

    theme = Path.home() / ".local/state/omarchy/current/theme"
    try:
        text = tomllib.loads((theme / "shell.toml").read_text())["bar"]["text"]
        dark = tomllib.loads((theme / "colors.toml").read_text())["background"]
        return str(text), str(dark)
    except (OSError, KeyError, tomllib.TOMLDecodeError):
        return "#b0ebe7", "#14021c"


# The top bar's colour test samples a strip along the top edge. Its height is a
# fraction of the frame, so it covers the same part of the screen however large
# the wallpaper is rendered; 4.2% is about twice the bar's real height.
BAR_STRIP_FRACTION = 0.042
# Wallpapers are rendered at this multiple of the display's native size.
DEFAULT_SCALE = 2
# Back off 12% from the flip point so the strip stays reliably on the light side.
BAR_MARGIN = 0.12


def bar_strip_rows(height: int) -> int:
    """How many top rows of a `height`-tall wallpaper the bar's colour test must cover.

    The bar is a fixed fraction of the screen, so the covered rows scale with
    the wallpaper's own pixel height: BAR_STRIP_FRACTION of it, never fewer
    than 8. (4.2% = 80 of 1920 rows, about twice the 26px bar at 1.6x scale.)
    """
    return max(8, round(height * BAR_STRIP_FRACTION))


def strip_luminance(img: Image.Image, rows: int) -> float:
    """Luminance of the mean colour of the top `rows` rows of `img`."""
    mean = np.asarray(img.crop((0, 0, img.width, rows))).reshape(-1, 3).mean(axis=0)
    return srgb_luminance((float(mean[0]), float(mean[1]), float(mean[2])))


# Facets are painted at SUPERSAMPLE x the output size and averaged down, so a
# diagonal edge gets fractional-coverage pixels instead of a staircase. Against
# exact area coverage, the worst edge pixel is off by about 143/255 at 1x, 36 at
# 2x, 22 at 4x and 9 at 8x, so 8x is visually exact.
SUPERSAMPLE = 8
# Output rows painted per band. Bounds memory: a band's canvas is
# width * s by BAND_ROWS * s pixels, whatever the image height.
BAND_ROWS = 96


def paint(
    pts: np.ndarray,
    tris: np.ndarray,
    colors: list[tuple[int, int, int]],
    width: int,
    height: int,
    supersample: int = SUPERSAMPLE,
) -> Image.Image:
    """Fill each triangle with its single flat color, antialiased, no seams.

    Paints the top `height` rows of a `width`-wide frame (pts are in output
    pixels). The frame's own height gives the whole image; `bar_strip_rows`
    gives the same top rows far more cheaply, which the bar search uses.

    Edges are smooth: each triangle is drawn at `supersample` x resolution and
    the canvas is box-averaged down, so an edge pixel is the mix of the two
    facets it separates (one clean step, no ramp wider than a pixel). The work
    is done in bands of BAND_ROWS output rows so the supersampled canvas never
    exceeds width * supersample by BAND_ROWS * supersample pixels.

    Two passes per band keep the edges true and the seams closed. First every
    triangle is drawn grown as an underlay, so no crack can show canvas colour.
    Then every triangle is drawn again at its exact geometry, which defines
    each edge's position. Coordinates are shifted back by half a supersampled
    pixel because Pillow fills a polygon inclusively of its boundary, which
    would otherwise make every facet half a sample too big.
    """
    s = supersample
    out = Image.new("RGB", (width, height))
    live = []  # (vertices, color, top, bottom) for every triangle in the frame
    for tri, rgb in zip(tris, colors):
        q = pts[tri]
        if q[:, 1].min() > height + 1:  # entirely below the painted rows
            continue
        v = q - q.mean(axis=0)
        grown = q + v / np.linalg.norm(v, axis=1, keepdims=True) * 1.5 / s
        live.append((q, grown, rgb, float(grown[:, 1].min()), float(grown[:, 1].max())))

    for top in range(0, height, BAND_ROWS):
        rows = min(BAND_ROWS, height - top)
        canvas = Image.new("RGB", (width * s, rows * s))
        draw = ImageDraw.Draw(canvas)
        mine = [t for t in live if t[4] >= top - 1 and t[3] <= top + rows + 1]

        def points(q: np.ndarray) -> list[tuple[float, float]]:
            return [(float(x * s - 0.5), float((y - top) * s - 0.5)) for x, y in q]

        for _q, grown, rgb, _a, _b in mine:  # underlay closes cracks
            draw.polygon(points(grown), fill=rgb)
        for q, _grown, rgb, _a, _b in mine:  # exact geometry defines the edges
            draw.polygon(points(q), fill=rgb)
        out.paste(canvas.resize((width, rows), Image.BOX), (0, top))
    return out


def scaled(rgb: tuple[float, float, float], k: float) -> tuple[int, int, int]:
    """Multiply a color by k, clamped to 0-255 and rounded."""
    return (
        int(round(min(max(rgb[0] * k, 0), 255))),
        int(round(min(max(rgb[1] * k, 0), 255))),
        int(round(min(max(rgb[2] * k, 0), 255))),
    )


def render(seed: int, width: int, height: int) -> Image.Image:
    """Render a `width` x `height` wallpaper for `seed`.

    Preconditions: width and height are at least 16.

    Postconditions: the image is exactly width x height, the triangles tile the
    frame exactly, and the top strip's mean luminance is at or below the point
    (less a safety margin) where Omarchy's bar would switch to dark text, so the
    bar text always stays light. Only facets that reach the strip are darkened
    to get there, by the smallest uniform factor that works; every other facet
    is untouched.
    """
    assert width >= 16 and height >= 16, f"size {width}x{height} too small"
    strip_rows = bar_strip_rows(height)
    p = params_for_seed(seed, width, height)
    rng = np.random.default_rng(seed + 1)
    pts = build_points(seed, p)
    tris = Delaunay(pts).simplices

    a, b, c = pts[tris[:, 0]], pts[tris[:, 1]], pts[tris[:, 2]]
    ab, ac = b - a, c - a
    area = np.abs(ab[:, 0] * ac[:, 1] - ab[:, 1] * ac[:, 0]).sum() / 2
    assert abs(area - width * height) < 1e-3 * width * height, f"mesh area {area} != frame {width * height}"

    bases: list[tuple[float, float, float]] = []
    touches_strip: list[bool] = []
    for tri in tris:
        q = pts[tri]
        cx, cy = q.mean(axis=0)
        base = flag_color(band_position(float(cx), float(cy), p), p.stops)
        shift = facet_light(q, p) * (1.0 + rng.uniform(-p.lightness_spread, p.lightness_spread))
        bases.append((base[0] * shift, base[1] * shift, base[2] * shift))
        touches_strip.append(bool(q[:, 1].min() < strip_rows))

    ceiling = bar_light_text_ceiling(*read_bar_colors(), margin=BAR_MARGIN)

    def colors_for(k: float) -> list[tuple[int, int, int]]:
        return [scaled(c, k if t else 1.0) for c, t in zip(bases, touches_strip)]

    def strip_for(k: float) -> float:
        return strip_luminance(paint(pts, tris, colors_for(k), width, height=strip_rows), strip_rows)

    k = 1.0
    if strip_for(1.0) > ceiling:
        # Luminance falls monotonically as k falls, so bisect for the largest k that fits.
        lo, hi = 0.5, 1.0
        assert strip_for(lo) <= ceiling, "cannot reach ceiling even at 50% brightness"
        for _ in range(12):
            mid = (lo + hi) / 2
            if strip_for(mid) <= ceiling:
                lo = mid
            else:
                hi = mid
        k = lo

    img = paint(pts, tris, colors_for(k), width, height=height)
    assert img.size == (width, height), f"rendered {img.size}, wanted {(width, height)}"
    got = strip_luminance(img, strip_rows)
    assert got <= ceiling, f"bar strip luminance {got:.4f} > ceiling {ceiling:.4f}; bar would flip to dark"
    return img


def write_atomic(img: Image.Image, out: Path) -> None:
    """Save as PNG via temp file + rename so readers never see a partial file."""
    tmp = out.with_name(f".{out.name}.tmp")
    img.save(tmp, "PNG", optimize=True)
    os.replace(tmp, out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out", type=Path)
    ap.add_argument("--seed", type=int, default=None, help="reproducible seed (default: random)")
    ap.add_argument(
        "--size",
        type=parse_size,
        default=None,
        metavar="WxH",
        help="exact output size in pixels; overrides the display size and --scale",
    )
    ap.add_argument(
        "--scale",
        type=int,
        default=DEFAULT_SCALE,
        help=f"multiply the main display's native size by this whole number (default {DEFAULT_SCALE})",
    )
    args = ap.parse_args()
    if args.scale < 1:
        ap.error(f"--scale must be at least 1, got {args.scale}")

    seed = args.seed if args.seed is not None else secrets.randbits(31)
    if args.size is not None:
        width, height = args.size
    else:
        native_w, native_h = display_size()
        width, height = native_w * args.scale, native_h * args.scale
    write_atomic(render(seed, width, height), args.out)
    print(f"wrote {args.out} ({width}x{height}, seed {seed})")


if __name__ == "__main__":
    main()
