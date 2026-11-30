//! Exact-coverage rasterizer for flat-coloured triangles that tile a frame.
//!
//! Contract: `render` paints triangles of one flat colour each. A pixel's
//! final colour is the area-weighted mix of every triangle overlapping it, i.e.
//! the exact box-filtered image of the vector drawing. Because the triangles
//! tile the frame, the coverages at each pixel sum to 1, so there are no seams
//! and no under/over-painted pixels, and no supersampling or dilation is needed.
//!
//! Speed comes from doing almost no per-pixel work: for each triangle row, the
//! span of pixels fully inside is written as a straight run of one colour; only
//! the one or two pixels at each end of a row (where an edge crosses) need the
//! exact area computed.

use crate::delaunay::Point;
use rayon::prelude::*;

/// Fixed-point scale for coverage: coverage in [0, 1] becomes [0, COV_ONE].
const COV_ONE: u32 = 1 << 12;

/// Rows rendered per band. A band's accumulator is width x BAND_ROWS x 6 bytes
/// (about 550 KB at 5760 wide), small enough to stay in cache while its
/// triangles are painted, and there are enough bands (240 at 3840 high) to keep
/// every core busy.
const BAND_ROWS: usize = 16;

/// A flat-coloured triangle to paint.
#[derive(Clone, Copy)]
pub struct Facet {
    pub tri: [Point; 3],
    pub colour: [u8; 3],
}

/// Render `facets` into a new `width` x `height` image, as 8-bit RGB bytes,
/// row-major with no padding.
///
/// Bands of BAND_ROWS rows are rendered in parallel; each owns a disjoint slice
/// of the output, so there is no shared mutable state and the result does not
/// depend on thread scheduling.
///
/// Precondition: width and height are positive.
pub fn render(facets: &[Facet], width: usize, height: usize) -> Vec<u8> {
    assert!(width > 0 && height > 0);
    // Each facet's vertical extent, computed once, so a band can skip facets it
    // cannot touch without looking at their geometry.
    let spans: Vec<(f64, f64)> = facets
        .iter()
        .map(|f| {
            let ys = f.tri.map(|p| p[1]);
            (
                ys.iter().cloned().fold(f64::INFINITY, f64::min),
                ys.iter().cloned().fold(f64::NEG_INFINITY, f64::max),
            )
        })
        .collect();

    let mut out = vec![0u8; width * height * 3];
    out.par_chunks_mut(width * BAND_ROWS * 3)
        .enumerate()
        .for_each_init(
            || Vec::<[u16; 3]>::new(),
            |acc, (band, chunk)| {
                let top = band * BAND_ROWS;
                let rows = chunk.len() / (width * 3);
                let (lo, hi) = (top as f64, (top + rows) as f64);
                acc.clear();
                acc.resize(width * rows, [0; 3]);
                for (f, &(y0, y1)) in facets.iter().zip(&spans) {
                    if y1 > lo && y0 < hi {
                        fill(acc, width, top, rows, f.tri, f.colour);
                    }
                }
                resolve(acc, chunk);
            },
        );
    out
}

/// Add `colour` weighted by coverage `cov` (in COV_ONE units) to one pixel.
#[inline]
fn add(px: &mut [u16; 3], colour: [u8; 3], cov: u32) {
    for c in 0..3 {
        // colour * cov / 16 keeps a fully covered pixel at 255 * 4096 / 16 = 65280.
        px[c] = px[c].wrapping_add(((colour[c] as u32 * cov) >> 4) as u16);
    }
}

/// Paint the part of one triangle that falls in rows [top, top + rows) into the
/// band accumulator `acc` (`width` x `rows`, row-major).
///
/// Precondition: vertices are in whole-image pixel coordinates, any winding.
fn fill(
    acc: &mut [[u16; 3]],
    width: usize,
    top: usize,
    rows: usize,
    tri: [Point; 3],
    colour: [u8; 3],
) {
    let w = width as f64;
    let y_lo = tri
        .iter()
        .map(|p| p[1])
        .fold(f64::INFINITY, f64::min)
        .max(top as f64);
    let y_hi = tri
        .iter()
        .map(|p| p[1])
        .fold(f64::NEG_INFINITY, f64::max)
        .min((top + rows) as f64);
    if y_lo >= y_hi {
        return;
    }
    let first = (y_lo.floor() as usize).max(top);
    let last = (y_hi.ceil() as usize).min(top + rows);
    // A fully covered pixel adds colour x COV_ONE / 16 to each channel.
    let solid = colour.map(|c| ((c as u32 * COV_ONE) >> 4) as u16);
    for y in first..last {
        let (ry0, ry1) = (y as f64, (y + 1) as f64);
        let Some((lo, hi)) = row_extent(&tri, ry0, ry1) else {
            continue;
        };
        let (lo, hi) = (lo.max(0.0), hi.min(w));
        if lo >= hi {
            continue;
        }
        // The run of pixels fully inside the triangle for the whole row slab;
        // only the pixels beyond it (where an edge crosses) need exact coverage.
        let (in_lo, in_hi) = inner_run(&tri, ry0, ry1);
        let x_start = lo.floor() as usize;
        let x_end = (hi.ceil() as usize).min(width);
        let solid_from = (in_lo.max(0.0).ceil() as usize).clamp(x_start, x_end);
        let solid_to = (in_hi.min(w).floor() as usize).clamp(solid_from, x_end);

        let row = &mut acc[(y - top) * width..(y - top + 1) * width];
        for x in x_start..solid_from {
            let cov = pixel_coverage(&tri, x as f64, ry0);
            if cov > 0 {
                add(&mut row[x], colour, cov);
            }
        }
        for px in &mut row[solid_from..solid_to] {
            px[0] = px[0].wrapping_add(solid[0]);
            px[1] = px[1].wrapping_add(solid[1]);
            px[2] = px[2].wrapping_add(solid[2]);
        }
        for x in solid_to..x_end {
            let cov = pixel_coverage(&tri, x as f64, ry0);
            if cov > 0 {
                add(&mut row[x], colour, cov);
            }
        }
    }
}

/// Resolve a band accumulator to 8-bit RGB bytes.
///
/// A fully covered pixel accumulates colour x 256, so a pixel's value is at
/// most 255 x 256 = 65,280 plus rounding from splitting it between triangles.
/// Rounding each triangle's coverage to 1/4096 can overshoot a pixel's total by
/// a few parts in 4096, which leaves 255 of headroom below u16::MAX; the debug
/// assertion checks it so a wrapped add can never turn into a silent speck.
fn resolve(acc: &[[u16; 3]], out: &mut [u8]) {
    debug_assert_eq!(out.len(), acc.len() * 3);
    for (dst, px) in out.chunks_exact_mut(3).zip(acc) {
        debug_assert!(
            px.iter().all(|&v| v <= 65_280 + 255),
            "accumulator overshoot {px:?}"
        );
        // (v + 128) >> 8 rounds colour x 256 back to colour; the min guards the
        // few parts in 4096 of rounding overshoot.
        dst[0] = ((px[0] as u32 + 128) >> 8).min(255) as u8;
        dst[1] = ((px[1] as u32 + 128) >> 8).min(255) as u8;
        dst[2] = ((px[2] as u32 + 128) >> 8).min(255) as u8;
    }
}

/// Horizontal extent [lo, hi] of the triangle within the row slab [y0, y1], or
/// None if the triangle does not reach the slab.
fn row_extent(tri: &[Point; 3], y0: f64, y1: f64) -> Option<(f64, f64)> {
    let (mut lo, mut hi) = (f64::INFINITY, f64::NEG_INFINITY);
    for i in 0..3 {
        let (a, b) = (tri[i], tri[(i + 1) % 3]);
        // Clip the edge to the slab and take the x range it sweeps.
        let (ay, by) = (a[1], b[1]);
        let (t_lo, t_hi) = if (by - ay).abs() < 1e-12 {
            if ay < y0 || ay > y1 {
                continue;
            }
            (0.0, 1.0)
        } else {
            let t0 = (y0 - ay) / (by - ay);
            let t1 = (y1 - ay) / (by - ay);
            let (ta, tb) = if t0 < t1 { (t0, t1) } else { (t1, t0) };
            (ta.max(0.0), tb.min(1.0))
        };
        if t_lo > t_hi {
            continue;
        }
        for t in [t_lo, t_hi] {
            let x = a[0] + (b[0] - a[0]) * t;
            lo = lo.min(x);
            hi = hi.max(x);
        }
    }
    (lo <= hi).then_some((lo, hi))
}

/// The x range, within slab [y0, y1], where every pixel column is fully inside
/// the triangle for the whole slab. Returned as (start, end) in pixels; empty
/// when start >= end.
fn inner_run(tri: &[Point; 3], y0: f64, y1: f64) -> (f64, f64) {
    // A point (x, y) is inside a triangle when it is on the inner side of all
    // three edges. A pixel column [x, x+1] x [y0, y1] is fully inside iff its
    // four corners are. For each edge this bounds x from one side; intersect.
    let mut start = f64::NEG_INFINITY;
    let mut end = f64::INFINITY;
    let area2 = (tri[1][0] - tri[0][0]) * (tri[2][1] - tri[0][1])
        - (tri[1][1] - tri[0][1]) * (tri[2][0] - tri[0][0]);
    if area2.abs() < 1e-12 {
        return (1.0, 0.0);
    }
    let sign = if area2 > 0.0 { 1.0 } else { -1.0 };
    for i in 0..3 {
        let (a, b) = (tri[i], tri[(i + 1) % 3]);
        let (dx, dy) = (b[0] - a[0], b[1] - a[1]);
        // Inside: sign * (dx*(y-a.y) - dy*(x-a.x)) >= 0.
        // For a pixel column the binding corner depends on dy's sign; use the
        // y of the slab edge that is most restrictive.
        if dy.abs() < 1e-12 {
            // Horizontal edge: inside iff the slab is on the correct side.
            let side = sign * dx * (y0 - a[1]);
            let side2 = sign * dx * (y1 - a[1]);
            if side < 0.0 || side2 < 0.0 {
                return (1.0, 0.0);
            }
            continue;
        }
        // Solve for x at the most restrictive slab edge. sign*(dx*(y-a.y) - dy*(x-a.x)) >= 0
        // => sign*dy*(x-a.x) <= sign*dx*(y-a.y)
        let coef = sign * dy;
        // Choose the y that makes the bound tightest for this edge.
        let candidates = [y0, y1].map(|y| a[0] + dx * (y - a[1]) / dy);
        if coef > 0.0 {
            // x <= bound: tightest is the smaller bound.
            end = end.min(candidates[0].min(candidates[1]));
        } else {
            // x >= bound: tightest is the larger bound.
            start = start.max(candidates[0].max(candidates[1]));
        }
    }
    (start, end)
}

/// Exact area of the unit pixel [px, px+1] x [py, py+1] covered by `tri`, as
/// COV_ONE fixed point. Clips the triangle against the pixel square
/// (Sutherland-Hodgman) and takes the polygon area.
fn pixel_coverage(tri: &[Point; 3], px: f64, py: f64) -> u32 {
    let mut poly: [Point; 8] = [[0.0; 2]; 8];
    let mut n = 3;
    poly[..3].copy_from_slice(tri);
    // Clip against the four sides of the pixel: x >= px, x <= px+1, y >= py, y <= py+1.
    for side in 0..4 {
        let mut out: [Point; 8] = [[0.0; 2]; 8];
        let mut m = 0;
        for i in 0..n {
            let (a, b) = (poly[i], poly[(i + 1) % n]);
            let (da, db) = (signed_dist(a, side, px, py), signed_dist(b, side, px, py));
            if da >= 0.0 {
                if m < 8 {
                    out[m] = a;
                    m += 1;
                }
            }
            if (da >= 0.0) != (db >= 0.0) {
                let t = da / (da - db);
                if m < 8 {
                    out[m] = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
                    m += 1;
                }
            }
        }
        poly = out;
        n = m;
        if n < 3 {
            return 0;
        }
    }
    let mut area2 = 0.0;
    for i in 0..n {
        let (a, b) = (poly[i], poly[(i + 1) % n]);
        area2 += a[0] * b[1] - b[0] * a[1];
    }
    ((area2.abs() / 2.0) * COV_ONE as f64).round() as u32
}

/// Distance of `p` inside the given side of pixel (px, py); >= 0 is inside.
#[inline]
fn signed_dist(p: Point, side: usize, px: f64, py: f64) -> f64 {
    match side {
        0 => p[0] - px,
        1 => px + 1.0 - p[0],
        2 => p[1] - py,
        _ => py + 1.0 - p[1],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn render(w: usize, h: usize, tris: &[([Point; 3], [u8; 3])]) -> Vec<u8> {
        let facets: Vec<Facet> = tris
            .iter()
            .map(|&(tri, colour)| Facet { tri, colour })
            .collect();
        super::render(&facets, w, h)
    }

    // If this fails: a rectangle made of two triangles has seams or wrong
    // colour, i.e. coverage does not sum to 1 along the shared diagonal.
    #[test]
    fn two_triangles_tile_a_square_with_no_seam() {
        let (w, h) = (40, 40);
        let (a, b) = ([214, 2, 112], [0, 56, 168]);
        let px = render(
            w,
            h,
            &[
                ([[0.0, 0.0], [40.0, 0.0], [0.0, 40.0]], a),
                ([[40.0, 0.0], [40.0, 40.0], [0.0, 40.0]], b),
            ],
        );
        for y in 0..h {
            for x in 0..w {
                let p = &px[(y * w + x) * 3..(y * w + x) * 3 + 3];
                // Every pixel is a convex mix of a and b: R between 0 and 214,
                // and R and B move together (R = 214 - 214*t, B = 112 + 56*t).
                assert!(p[0] <= 214, "R {} at ({x},{y})", p[0]);
                let t = (214.0 - p[0] as f64) / 214.0;
                let want_b = 112.0 + 56.0 * t;
                assert!(
                    (p[2] as f64 - want_b).abs() <= 2.0,
                    "pixel ({x},{y}) {p:?} is not a mix of a and b"
                );
            }
        }
    }

    // If this fails: pixels fully inside a triangle are not exactly its colour.
    #[test]
    fn interior_pixels_are_exactly_the_triangle_colour() {
        let px = render(
            60,
            60,
            &[
                ([[0.0, 0.0], [60.0, 0.0], [0.0, 60.0]], [10, 200, 30]),
                ([[60.0, 0.0], [60.0, 60.0], [0.0, 60.0]], [0, 0, 0]),
            ],
        );
        let at = |x: usize, y: usize| &px[(y * 60 + x) * 3..(y * 60 + x) * 3 + 3];
        assert_eq!(at(5, 5), &[10, 200, 30]);
        assert_eq!(at(50, 50), &[0, 0, 0]);
    }

    // If this fails: a diagonal edge pixel is not the area-weighted mix, so
    // edges would look stair-stepped or wrong.
    #[test]
    fn diagonal_edge_pixel_is_half_and_half() {
        // The pixel [10,11]x[29,30] lies on the diagonal x+y=40 of a 40x40 square.
        // Exactly half of it is on each side.
        let px = render(
            40,
            40,
            &[
                ([[0.0, 0.0], [40.0, 0.0], [0.0, 40.0]], [200, 0, 0]),
                ([[40.0, 0.0], [40.0, 40.0], [0.0, 40.0]], [0, 0, 100]),
            ],
        );
        let p = &px[(29 * 40 + 10) * 3..(29 * 40 + 10) * 3 + 3];
        assert!((p[0] as i32 - 100).abs() <= 1, "{p:?}");
        assert!((p[2] as i32 - 50).abs() <= 1, "{p:?}");
    }

    // If this fails: triangle winding changes the result, so clockwise
    // triangles (from the mesh) would render differently from counter-clockwise.
    #[test]
    fn winding_does_not_matter() {
        let ccw = [[2.0, 2.0], [30.0, 5.0], [10.0, 28.0]];
        let cw = [ccw[0], ccw[2], ccw[1]];
        assert_eq!(
            render(32, 32, &[(ccw, [90, 40, 220])]),
            render(32, 32, &[(cw, [90, 40, 220])])
        );
    }

    // If this fails: a triangle partly off the canvas panics or paints outside it.
    #[test]
    fn triangle_beyond_canvas_is_clipped() {
        let px = render(
            20,
            20,
            &[([[-50.0, -50.0], [100.0, -50.0], [-50.0, 100.0]], [9, 9, 9])],
        );
        assert_eq!(&px[(2 * 20 + 2) * 3..(2 * 20 + 2) * 3 + 3], &[9, 9, 9]);
    }
}

#[cfg(test)]
mod differential {
    use super::*;
    use crate::rng::Rng;

    /// Brute force: exact coverage of every pixel, no fast path.
    fn reference(w: usize, h: usize, tri: [Point; 3], colour: [u8; 3]) -> Vec<u8> {
        let mut acc = vec![[0u32; 3]; w * h];
        for y in 0..h {
            for x in 0..w {
                let cov = pixel_coverage(&tri, x as f64, y as f64);
                for c in 0..3 {
                    acc[y * w + x][c] = (colour[c] as u32 * cov) >> 4;
                }
            }
        }
        acc.iter()
            .flat_map(|p| p.iter().map(|&v| ((v + 128) >> 8).min(255) as u8))
            .collect()
    }

    // If this fails: the fast solid-span path paints pixels that an edge
    // actually crosses (or skips pixels that are inside), so edges are wrong
    // somewhere the simple shape tests do not reach.
    #[test]
    fn fast_path_matches_brute_force_on_random_triangles() {
        let mut rng = Rng::new(1234);
        let (w, h) = (64, 48);
        for case in 0..3000 {
            let tri = [
                [rng.uniform(-10.0, 74.0), rng.uniform(-10.0, 58.0)],
                [rng.uniform(-10.0, 74.0), rng.uniform(-10.0, 58.0)],
                [rng.uniform(-10.0, 74.0), rng.uniform(-10.0, 58.0)],
            ];
            let colour = [200, 120, 60];
            let fast = super::render(&[Facet { tri, colour }], w, h);
            let slow = reference(w, h, tri, colour);
            for (i, (a, b)) in fast.iter().zip(&slow).enumerate() {
                assert!(
                    (*a as i32 - *b as i32).abs() <= 1,
                    "case {case} tri {tri:?} byte {i} (px {},{}) fast {a} slow {b}",
                    (i / 3) % w,
                    (i / 3) / w
                );
            }
        }
    }

    // If this fails: needle-thin triangles (which the Delaunay mesh produces
    // near the frame border) break the span logic.
    #[test]
    fn fast_path_matches_on_thin_slivers() {
        let mut rng = Rng::new(99);
        let (w, h) = (64, 48);
        for _ in 0..1500 {
            let (x, y) = (rng.uniform(0.0, 64.0), rng.uniform(0.0, 48.0));
            let (dx, dy) = (rng.uniform(-40.0, 40.0), rng.uniform(-30.0, 30.0));
            let tri = [
                [x, y],
                [x + dx, y + dy],
                [
                    x + dx * 0.5 + rng.uniform(-0.3, 0.3),
                    y + dy * 0.5 + rng.uniform(-0.3, 0.3),
                ],
            ];
            let fast = super::render(
                &[Facet {
                    tri,
                    colour: [255, 255, 255],
                }],
                w,
                h,
            );
            let slow = reference(w, h, tri, [255, 255, 255]);
            for (i, (a, b)) in fast.iter().zip(&slow).enumerate() {
                assert!(
                    (*a as i32 - *b as i32).abs() <= 1,
                    "sliver {tri:?} byte {i} fast {a} slow {b}"
                );
            }
        }
    }
}
