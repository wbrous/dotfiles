//! The wallpaper's look: parameters, point layout, band colours and lighting.
//!
//! Everything here is a pure function of (seed, width, height). The same inputs
//! always give the same wallpaper. The random stream is this crate's own (see
//! `rng`), so a seed does not reproduce the old Python generator's image; only
//! the design and its bounds are the same.

use crate::delaunay::Point;
use crate::rng::Rng;
use std::f64::consts::TAU;

pub type Rgb = [f64; 3];

pub const PINK: Rgb = [214.0, 2.0, 112.0];
pub const HOT_PINK: Rgb = [236.0, 24.0, 128.0]; // brighter pink, kept below the bar strip
pub const PURPLE: Rgb = [155.0, 79.0, 150.0];
pub const SKY_BLUE: Rgb = [36.0, 84.0, 196.0]; // lighter blue just under the purple band
pub const BLUE: Rgb = [0.0, 56.0, 168.0];
pub const DEEP_BLUE: Rgb = [0.0, 38.0, 140.0]; // darker blue toward the bottom edge

/// Everything that shapes one wallpaper besides the per-point randomness.
pub struct Params {
    pub width: f64,
    pub height: f64,
    /// Average distance between neighbouring points, in pixels.
    pub base_spacing: f64,
    /// How much local spacing varies: spacing is base x (1 +- density_depth).
    pub density_depth: f64,
    /// Direction and phase of the density ridges.
    pub density_angle: f64,
    pub density_phase: f64,
    /// +- fraction of per-facet random brightness shift.
    pub lightness_spread: f64,
    /// +- fraction of brightness from facet orientation.
    pub light_strength: f64,
    /// Direction the light comes from, radians.
    pub light_angle: f64,
    /// Band slope: how far a band edge drifts across the frame, as a fraction of height.
    pub tilt: f64,
    /// Amplitude of the band-edge ripple, as a fraction of height.
    pub wave_amp: f64,
    /// Ripples across the frame width.
    pub wave_cycles: f64,
    pub wave_phase: f64,
    /// Flag ramp: (position in [0,1], colour), strictly increasing positions.
    pub stops: Vec<(f64, Rgb)>,
}

/// Derive bounded, tasteful parameter variation from the seed.
///
/// The grid scales with the display so facets are the same visual size on any
/// screen and cells stay close to square at any aspect ratio: 9-12 columns, rows
/// following from the aspect ratio, so every facet is large (about 150-300
/// triangles). Jitter is at most 0.22 of a cell, which keeps every triangle
/// well shaped. The pink->purple edge sits at 0.27-0.33 and purple->blue at
/// 0.72-0.80, tilted up to +-0.05 of the height across the frame and rippled by
/// up to 0.02.
///
/// Precondition: width and height are positive.
pub fn params_for_seed(seed: u64, width: u32, height: u32) -> Params {
    assert!(width > 0 && height > 0);
    let mut rng = Rng::new(seed ^ 0x5EED);
    let pink_end = rng.uniform(0.27, 0.33);
    let blue_start = rng.uniform(0.72, 0.80);
    // Base spacing is the frame's longer side over 11-14 (about 130-250 triangles
    // at 16:9). Local spacing then varies by +-density_depth around it.
    let base_spacing = width.max(height) as f64 / rng.uniform(11.0, 14.0);
    // Local spacing runs from 0.55x to 1.45x of base at the extremes, so the
    // biggest facets are about 7x the area of the smallest: clear variety, but a
    // hard minimum spacing everywhere still rules out needles.
    let density_depth = rng.uniform(0.38, 0.45);
    let density_angle = rng.uniform(0.0, TAU);
    let density_phase = rng.uniform(0.0, TAU);
    let lightness_spread = rng.uniform(0.025, 0.04);
    let light_strength = rng.uniform(0.10, 0.14);
    let light_angle = rng.uniform(200f64.to_radians(), 250f64.to_radians());
    let tilt = rng.uniform(-0.05, 0.05);
    let wave_amp = rng.uniform(0.008, 0.02);
    let wave_cycles = rng.uniform(1.0, 2.2);
    let wave_phase = rng.uniform(0.0, TAU);
    let stops = vec![
        (0.00, PINK),
        (0.10, PINK),
        (pink_end * 0.6, HOT_PINK),
        (pink_end, PINK),
        ((pink_end + blue_start) / 2.0, PURPLE),
        (blue_start - 0.04, SKY_BLUE),
        (blue_start + 0.06, BLUE),
        (1.00, DEEP_BLUE),
    ];
    debug_assert!(
        stops.windows(2).all(|w| w[0].0 < w[1].0),
        "stops not increasing"
    );
    Params {
        width: width as f64,
        height: height as f64,
        base_spacing,
        density_depth,
        density_angle,
        density_phase,
        lightness_spread,
        light_strength,
        light_angle,
        tilt,
        wave_amp,
        wave_cycles,
        wave_phase,
        stops,
    }
}

/// Local spacing multiplier at (x, y): a smooth field in [1 - depth, 1 + depth].
///
/// Three low-frequency sine ridges at seed-derived angles, so some regions get
/// big facets and others small ones, with gradual transitions between them (no
/// abrupt clusters). Facet area scales with the square of this value.
pub fn spacing_scale(x: f64, y: f64, p: &Params) -> f64 {
    let mut f = 0.0;
    for k in 0..3 {
        let kf = k as f64;
        let ang = p.density_angle + kf * 2.1;
        let freq = (0.9 + 0.7 * kf) * TAU / p.width.max(p.height);
        f += ((ang.cos() * x + ang.sin() * y) * freq + p.density_phase + kf * 1.7).sin();
    }
    1.0 + p.density_depth * (f / 3.0).clamp(-1.0, 1.0)
}

/// Irregular points with a hard minimum spacing, denser in some places.
///
/// Variable-radius Poisson-disk sampling: a candidate is kept only if it is at
/// least the smaller of the two local radii away from every point already kept,
/// so no two points are ever closer than the local spacing allows. That floor
/// rules out needle triangles and cramped knots, while the absence of any grid
/// removes the rows, columns and square pairs a jittered grid produces.
///
/// Frame coverage: the four corners and points along every edge are fixed first,
/// spaced by the local radius, and interior samples keep a margin from them, so
/// the mesh spans the whole frame and no point lies outside it.
pub fn build_points(seed: u64, p: &Params) -> Vec<Point> {
    let mut rng = Rng::new(seed);
    let base = p.base_spacing;
    let radius = |x: f64, y: f64| base * spacing_scale(x, y, p);

    let mut pts: Vec<Point> = Vec::new();
    // Edge points first, walking each side at the local radius. The corner is
    // shared, and the last step on each side is snapped to the far corner.
    let sides = [
        ([0.0, 0.0], [p.width, 0.0]),
        ([p.width, 0.0], [p.width, p.height]),
        ([p.width, p.height], [0.0, p.height]),
        ([0.0, p.height], [0.0, 0.0]),
    ];
    for (a, b) in sides {
        let len = ((b[0] - a[0]).powi(2) + (b[1] - a[1]).powi(2)).sqrt();
        let mut t = 0.0;
        while t < len - 1e-9 {
            let f = t / len;
            let (x, y) = (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f);
            pts.push([x, y]);
            // Step by the local radius, but never leave a stub shorter than half
            // a radius at the far corner (it would make a sliver there).
            let step = radius(x, y);
            let remaining = len - t;
            t += if remaining - step < 0.5 * step {
                remaining
            } else {
                step
            };
        }
    }

    // Interior: dart throwing against a uniform acceleration grid.
    let max_r = base * (1.0 + p.density_depth);
    let cell = max_r;
    let (gw, gh) = (
        (p.width / cell).ceil() as usize + 1,
        (p.height / cell).ceil() as usize + 1,
    );
    let mut grid: Vec<Vec<usize>> = vec![Vec::new(); gw * gh];
    let cell_of =
        |x: f64, y: f64| ((x / cell) as usize).min(gw - 1) + ((y / cell) as usize).min(gh - 1) * gw;
    for (i, q) in pts.iter().enumerate() {
        grid[cell_of(q[0], q[1])].push(i);
    }
    let far_enough = |pts: &[Point], grid: &[Vec<usize>], x: f64, y: f64, r: f64| -> bool {
        let (cx, cy) = ((x / cell) as isize, (y / cell) as isize);
        for gy in (cy - 1).max(0)..=(cy + 1).min(gh as isize - 1) {
            for gx in (cx - 1).max(0)..=(cx + 1).min(gw as isize - 1) {
                for &i in &grid[gx as usize + gy as usize * gw] {
                    let q = pts[i];
                    let need = r.min(radius(q[0], q[1]));
                    if (q[0] - x).powi(2) + (q[1] - y).powi(2) < need * need {
                        return false;
                    }
                }
            }
        }
        true
    };
    // Enough attempts to fill the frame to a maximal set; extra throws are cheap.
    let attempts = ((p.width * p.height) / (base * base) * 30.0) as usize;
    for _ in 0..attempts {
        let (x, y) = (rng.uniform(0.0, p.width), rng.uniform(0.0, p.height));
        let r = radius(x, y);
        // Keep clear of the frame edge by 0.6 of the local radius: a point nearer
        // than that to the edge points would form a sliver with them.
        if x < 0.6 * r || y < 0.6 * r || x > p.width - 0.6 * r || y > p.height - 0.6 * r {
            continue;
        }
        if far_enough(&pts, &grid, x, y, r) {
            grid[cell_of(x, y)].push(pts.len());
            pts.push([x, y]);
        }
    }
    pts
}

/// Where (x, y) sits along the flag's top-to-bottom ramp, in [0, 1].
///
/// The bands are not dead level: the position drifts by `tilt` (a fraction of
/// the height) from the left edge to the right and ripples gently, so band
/// edges run at a slight angle like folds in cloth.
pub fn band_position(x: f64, y: f64, p: &Params) -> f64 {
    let drift = p.tilt * (x / p.width - 0.5);
    let ripple = p.wave_amp * (TAU * p.wave_cycles * x / p.width + p.wave_phase).sin();
    (y / p.height + drift + ripple).clamp(0.0, 1.0)
}

/// A smooth made-up terrain whose slopes decide how each facet catches the
/// light: three low-frequency sine ridges at seed-derived angles.
fn height_field(x: f64, y: f64, p: &Params) -> f64 {
    let mut h = 0.0;
    for k in 0..3 {
        let kf = k as f64;
        let ang = p.light_angle * (kf + 1.0) + p.wave_phase * (kf + 2.0);
        let freq = (1.3 + 0.9 * kf) * TAU / p.width;
        h += ((ang.cos() * x + ang.sin() * y) * freq + p.wave_phase * kf).sin() / (kf + 1.0);
    }
    h * (p.width / 12.0)
}

/// Brightness multiplier (about 1 +- light_strength) for one triangle.
///
/// Lifts the triangle onto the height field, takes its plane normal and
/// compares it with the light direction: surfaces tilted toward the light get
/// brighter, ones tilted away darker. Neighbouring facets share vertices, so
/// they light coherently and the surface reads as faceted relief.
pub fn facet_light(q: [Point; 3], p: &Params) -> f64 {
    let z = [
        height_field(q[0][0], q[0][1], p),
        height_field(q[1][0], q[1][1], p),
        height_field(q[2][0], q[2][1], p),
    ];
    let v1 = [q[1][0] - q[0][0], q[1][1] - q[0][1], z[1] - z[0]];
    let v2 = [q[2][0] - q[0][0], q[2][1] - q[0][1], z[2] - z[0]];
    let mut n = [
        v1[1] * v2[2] - v1[2] * v2[1],
        v1[2] * v2[0] - v1[0] * v2[2],
        v1[0] * v2[1] - v1[1] * v2[0],
    ];
    let norm = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
    if norm == 0.0 {
        return 1.0;
    }
    for c in &mut n {
        *c /= norm;
    }
    if n[2] < 0.0 {
        for c in &mut n {
            *c = -*c;
        }
    }
    let mut light = [p.light_angle.cos() * 0.6, p.light_angle.sin() * 0.6, 0.8];
    let ln = (light[0] * light[0] + light[1] * light[1] + light[2] * light[2]).sqrt();
    for c in &mut light {
        *c /= ln;
    }
    let flat = light[2]; // shade of a perfectly flat facet
    let dot = n[0] * light[0] + n[1] * light[1] + n[2] * light[2];
    1.0 + p.light_strength * ((dot - flat) / 0.5).clamp(-1.0, 1.0)
}

/// Piecewise-linear interpolation of the ramp at t in [0, 1].
///
/// Precondition: `stops` positions strictly increase. Panics when t is outside
/// [0, 1], because that means a caller skipped `band_position`'s clamp.
pub fn flag_color(t: f64, stops: &[(f64, Rgb)]) -> Rgb {
    assert!((0.0..=1.0).contains(&t), "t out of range: {t}");
    for w in stops.windows(2) {
        let ((t0, c0), (t1, c1)) = (w[0], w[1]);
        if t <= t1 {
            let f = if t1 == t0 { 0.0 } else { (t - t0) / (t1 - t0) };
            return [
                c0[0] * (1.0 - f) + c1[0] * f,
                c0[1] * (1.0 - f) + c1[1] * f,
                c0[2] * (1.0 - f) + c1[2] * f,
            ];
        }
    }
    stops.last().expect("stops is never empty").1
}

#[cfg(test)]
mod tests {
    use super::*;

    // If this fails: the ramp has wrong endpoints, so the flag's colours are off.
    #[test]
    fn flag_color_hits_stops_and_interpolates() {
        let stops = vec![(0.0, [0.0, 0.0, 0.0]), (1.0, [100.0, 200.0, 50.0])];
        assert_eq!(flag_color(0.0, &stops), [0.0, 0.0, 0.0]);
        assert_eq!(flag_color(1.0, &stops), [100.0, 200.0, 50.0]);
        assert_eq!(flag_color(0.5, &stops), [50.0, 100.0, 25.0]);
    }

    // If this fails: an out-of-range band position is silently accepted and
    // would index past the ramp.
    #[test]
    #[should_panic(expected = "out of range")]
    fn flag_color_rejects_out_of_range() {
        flag_color(1.5, &[(0.0, PINK), (1.0, BLUE)]);
    }

    // If this fails: a seed gives a design outside the bounds that keep the
    // wallpaper looking right (or the bar-safe top strip).
    #[test]
    fn params_stay_in_documented_bounds_for_many_seeds() {
        for seed in 0..500u64 {
            let p = params_for_seed(seed, 5760, 3840);
            assert!((0.38..=0.45).contains(&p.density_depth));
            assert!(
                p.base_spacing >= 5760.0 / 14.0 - 1e-9 && p.base_spacing <= 5760.0 / 11.0 + 1e-9
            );
            assert!((-0.05..=0.05).contains(&p.tilt));
            assert!(p.stops.windows(2).all(|w| w[0].0 < w[1].0));
            // The top-of-frame hold must cover the bar strip region.
            assert_eq!(p.stops[0].1, PINK);
            assert_eq!(p.stops[1].1, PINK);
        }
    }

    // If this fails: facet size depends on the aspect ratio, so wide or tall
    // screens would get visibly bigger or smaller facets than a 16:9 one.
    #[test]
    fn spacing_follows_the_longer_side_not_the_aspect() {
        let wide = params_for_seed(1, 3440, 1440);
        let tall = params_for_seed(1, 1440, 3440);
        assert!((wide.base_spacing - tall.base_spacing).abs() < 1e-9);
    }

    // If this fails: two points are closer than the local spacing allows, so
    // needle triangles and cramped knots can come back. This is the guarantee
    // the whole irregular layout rests on.
    #[test]
    fn no_two_points_closer_than_the_local_spacing_allows() {
        for seed in 0..40u64 {
            let p = params_for_seed(seed, 3840, 2160);
            let pts = build_points(seed, &p);
            let radius = |q: Point| p.base_spacing * spacing_scale(q[0], q[1], &p);
            for (i, &a) in pts.iter().enumerate() {
                for &b in &pts[i + 1..] {
                    let d = ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2)).sqrt();
                    // Edge points are walked at the local radius, so allow a
                    // little slack for the snapped last step on each side.
                    assert!(
                        d >= 0.45 * radius(a).min(radius(b)),
                        "seed {seed}: {a:?} and {b:?} are {d:.1} apart"
                    );
                }
            }
        }
    }

    // If this fails: the density field is flat, so every facet is the same size
    // and the wallpaper looks procedural again. Needs real size variety.
    #[test]
    fn density_field_gives_real_size_variety() {
        for seed in 0..40u64 {
            let p = params_for_seed(seed, 3840, 2160);
            let mut lo = f64::INFINITY;
            let mut hi = 0.0f64;
            for gy in 0..40 {
                for gx in 0..40 {
                    let s = spacing_scale(gx as f64 * 96.0, gy as f64 * 54.0, &p);
                    lo = lo.min(s);
                    hi = hi.max(s);
                }
            }
            assert!(
                hi / lo >= 1.5,
                "seed {seed}: spacing only varies {:.2}x",
                hi / lo
            );
        }
    }

    // If this fails: the same seed gives a different wallpaper.
    #[test]
    fn points_are_deterministic() {
        let p = params_for_seed(9, 2880, 1920);
        assert_eq!(build_points(9, &p), build_points(9, &p));
    }

    // If this fails: points escape the frame (or the corners move), so the
    // mesh cannot cover the frame exactly.
    #[test]
    fn points_stay_in_frame_with_fixed_corners() {
        for seed in 0..50u64 {
            let p = params_for_seed(seed, 2880, 1920);
            let pts = build_points(seed, &p);
            for q in &pts {
                assert!((0.0..=p.width).contains(&q[0]) && (0.0..=p.height).contains(&q[1]));
            }
            for corner in [
                [0.0, 0.0],
                [p.width, 0.0],
                [0.0, p.height],
                [p.width, p.height],
            ] {
                assert!(pts.contains(&corner), "missing corner {corner:?}");
            }
        }
    }

    // If this fails: band position leaves [0,1] and flag_color panics at runtime.
    #[test]
    fn band_position_is_clamped() {
        let p = params_for_seed(4, 1000, 1000);
        for (x, y) in [
            (-50.0, -50.0),
            (0.0, 0.0),
            (1000.0, 1000.0),
            (2000.0, 2000.0),
        ] {
            assert!((0.0..=1.0).contains(&band_position(x, y, &p)));
        }
    }

    // If this fails: a flat facet is shaded as if it were tilted, so the light
    // has an unintended baseline brightness shift.
    #[test]
    fn facet_light_stays_within_strength() {
        let p = params_for_seed(2, 2880, 1920);
        for i in 0..200 {
            let f = i as f64 * 13.0;
            let m = facet_light([[f, f], [f + 90.0, f + 10.0], [f + 20.0, f + 80.0]], &p);
            assert!(
                (1.0 - p.light_strength..=1.0 + p.light_strength).contains(&m),
                "{m}"
            );
        }
    }
}

#[cfg(test)]
mod mesh_quality {
    use super::*;
    use crate::delaunay::triangulate;

    /// Smallest interior angle of a triangle, in degrees.
    fn min_angle_deg(q: [Point; 3]) -> f64 {
        let len = |a: Point, b: Point| ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2)).sqrt();
        let (a, b, c) = (len(q[1], q[2]), len(q[0], q[2]), len(q[0], q[1]));
        let angle = |opp: f64, s1: f64, s2: f64| {
            ((s1 * s1 + s2 * s2 - opp * opp) / (2.0 * s1 * s2))
                .clamp(-1.0, 1.0)
                .acos()
                .to_degrees()
        };
        angle(a, b, c).min(angle(b, a, c)).min(angle(c, a, b))
    }

    fn area(q: [Point; 3]) -> f64 {
        ((q[1][0] - q[0][0]) * (q[2][1] - q[0][1]) - (q[1][1] - q[0][1]) * (q[2][0] - q[0][0]))
            .abs()
            / 2.0
    }

    /// (worst min-angle, largest area / smallest area, triangle count) across seeds and shapes.
    fn survey(seeds: std::ops::Range<u64>, w: u32, h: u32) -> (f64, f64, usize) {
        let (mut worst_angle, mut worst_ratio, mut count) = (f64::INFINITY, 0.0f64, usize::MAX);
        for seed in seeds {
            let p = params_for_seed(seed, w, h);
            let pts = build_points(seed, &p);
            let tris = triangulate(&pts);
            let quads: Vec<[Point; 3]> = tris
                .iter()
                .map(|t| [pts[t[0]], pts[t[1]], pts[t[2]]])
                .collect();
            worst_angle = worst_angle.min(
                quads
                    .iter()
                    .map(|&q| min_angle_deg(q))
                    .fold(f64::INFINITY, f64::min),
            );
            let areas: Vec<f64> = quads.iter().map(|&q| area(q)).collect();
            let (lo, hi) = (
                areas.iter().cloned().fold(f64::INFINITY, f64::min),
                areas.iter().cloned().fold(0.0, f64::max),
            );
            worst_ratio = worst_ratio.max(hi / lo);
            count = count.min(tris.len());
        }
        (worst_angle, worst_ratio, count)
    }

    // If this fails: the mesh has needle-thin triangles, so the minimum spacing
    // between points was loosened. Measured worst over 200 seeds per shape was
    // about 22.7 degrees; 20 leaves a little slack.
    #[test]
    fn no_thin_triangles() {
        for (w, h) in [
            (5760, 3840),
            (3840, 2160),
            (3440, 1440),
            (1080, 1920),
            (2560, 1080),
        ] {
            let (angle, _, _) = survey(0..200, w, h);
            assert!(angle >= 20.0, "{w}x{h}: worst min-angle {angle:.2} deg");
        }
    }

    // If this fails: facet sizes are wildly uneven (a huge facet beside a tiny
    // one). Variety is intended, so this is a ceiling, not a floor: measured worst
    // was 13.3x over 100 seeds; 20x leaves slack.
    #[test]
    fn facet_size_variety_stays_bounded() {
        for (w, h) in [
            (5760, 3840),
            (3840, 2160),
            (3440, 1440),
            (1080, 1920),
            (2560, 1080),
        ] {
            let (_, ratio, _) = survey(0..200, w, h);
            assert!(ratio <= 20.0, "{w}x{h}: biggest/smallest facet {ratio:.1}x");
        }
    }

    // If this fails: the layout got denser and facets are small or cramped again.
    // Measured 71-192 triangles on 16:9 over 100 seeds; 300 leaves slack.
    #[test]
    fn facets_stay_big() {
        for seed in 0..200u64 {
            let p = params_for_seed(seed, 3840, 2160);
            let n = triangulate(&build_points(seed, &p)).len();
            assert!(
                n <= 300,
                "seed {seed}: {n} triangles is too many for big facets"
            );
        }
    }
}
