//! Delaunay triangulation of a 2D point set (Bowyer-Watson).
//!
//! Contract: `triangulate(points)` returns triangles as index triples into
//! `points`, counter-clockwise, covering the convex hull of the points exactly
//! once. Degenerate (zero-area) triangles are never returned. The caller is
//! expected to verify coverage (the wallpaper checks that triangle areas sum to
//! the frame area).
//!
//! Complexity is O(n^2) worst case, which is irrelevant at the ~1,000 points a
//! wallpaper uses (well under a millisecond).

pub type Point = [f64; 2];
pub type Tri = [usize; 3];

/// Twice the signed area of (a, b, c); positive when counter-clockwise.
fn orient(a: Point, b: Point, c: Point) -> f64 {
    (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
}

/// True when `p` lies strictly inside the circumcircle of counter-clockwise
/// triangle (a, b, c). Uses the standard 3x3 incircle determinant, translated
/// so `p` is the origin for numerical stability.
fn in_circumcircle(a: Point, b: Point, c: Point, p: Point) -> bool {
    let (ax, ay) = (a[0] - p[0], a[1] - p[1]);
    let (bx, by) = (b[0] - p[0], b[1] - p[1]);
    let (cx, cy) = (c[0] - p[0], c[1] - p[1]);
    let det = (ax * ax + ay * ay) * (bx * cy - cx * by) - (bx * bx + by * by) * (ax * cy - cx * ay)
        + (cx * cx + cy * cy) * (ax * by - bx * ay);
    det > 0.0
}

/// Triangulate `points`. Precondition: at least 3 points, no NaN/inf, and the
/// points are not all collinear.
pub fn triangulate(points: &[Point]) -> Vec<Tri> {
    assert!(points.len() >= 3, "need at least 3 points");
    assert!(
        points.iter().all(|p| p[0].is_finite() && p[1].is_finite()),
        "non-finite point"
    );

    let n = points.len();
    let (mut min_x, mut min_y) = (f64::INFINITY, f64::INFINITY);
    let (mut max_x, mut max_y) = (f64::NEG_INFINITY, f64::NEG_INFINITY);
    for p in points {
        min_x = min_x.min(p[0]);
        min_y = min_y.min(p[1]);
        max_x = max_x.max(p[0]);
        max_y = max_y.max(p[1]);
    }
    let span = (max_x - min_x).max(max_y - min_y).max(1.0);
    let (mid_x, mid_y) = ((min_x + max_x) / 2.0, (min_y + max_y) / 2.0);

    // Super-triangle far outside the data so its vertices cannot cut into the hull.
    let big = span * 1.0e4;
    let mut pts: Vec<Point> = points.to_vec();
    pts.push([mid_x - big, mid_y - big]);
    pts.push([mid_x + big, mid_y - big]);
    pts.push([mid_x, mid_y + big]);
    let (s0, s1, s2) = (n, n + 1, n + 2);

    let mut tris: Vec<Tri> = vec![[s0, s1, s2]];
    debug_assert!(orient(pts[s0], pts[s1], pts[s2]) > 0.0);

    let mut bad: Vec<usize> = Vec::new();
    let mut edges: Vec<(usize, usize)> = Vec::new();
    for (i, &p) in points.iter().enumerate() {
        bad.clear();
        for (t, tri) in tris.iter().enumerate() {
            if in_circumcircle(pts[tri[0]], pts[tri[1]], pts[tri[2]], p) {
                bad.push(t);
            }
        }

        // The cavity boundary is every edge of a bad triangle that no other bad
        // triangle shares.
        edges.clear();
        for &t in &bad {
            let tri = tris[t];
            for k in 0..3 {
                edges.push((tri[k], tri[(k + 1) % 3]));
            }
        }
        let boundary: Vec<(usize, usize)> = edges
            .iter()
            .filter(|&&(a, b)| !edges.iter().any(|&(c, d)| (c, d) == (b, a)))
            .copied()
            .collect();

        // Remove bad triangles (high index first so swap_remove stays valid).
        for &t in bad.iter().rev() {
            tris.swap_remove(t);
        }
        for (a, b) in boundary {
            // Skip a collinear fan edge: it would add a zero-area sliver.
            if orient(pts[a], pts[b], p).abs() > 1.0e-9 {
                let mut tri = [a, b, i];
                if orient(pts[a], pts[b], p) < 0.0 {
                    tri.swap(0, 1);
                }
                tris.push(tri);
            }
        }
    }

    tris.retain(|t| t.iter().all(|&v| v < n));
    tris
}

#[cfg(test)]
mod tests {
    use super::*;

    fn area(points: &[Point], t: Tri) -> f64 {
        orient(points[t[0]], points[t[1]], points[t[2]]) / 2.0
    }

    // If this fails: the triangulation leaves holes or overlaps, so the
    // wallpaper would have gaps or double-painted regions.
    #[test]
    fn tiles_a_rectangle_exactly() {
        let (w, h) = (1000.0, 600.0);
        let mut pts = vec![[0.0, 0.0], [w, 0.0], [w, h], [0.0, h]];
        // Border points (collinear with the frame edges) and interior points.
        for i in 1..5 {
            let f = i as f64 / 5.0;
            pts.push([w * f, 0.0]);
            pts.push([w * f, h]);
            pts.push([0.0, h * f]);
            pts.push([w, h * f]);
        }
        for (x, y) in [
            (300.0, 200.0),
            (700.0, 400.0),
            (500.0, 300.0),
            (150.0, 450.0),
        ] {
            pts.push([x, y]);
        }
        let tris = triangulate(&pts);
        let total: f64 = tris.iter().map(|&t| area(&pts, t)).sum();
        assert!((total - w * h).abs() < 1e-6, "area {total} vs {}", w * h);
    }

    // If this fails: a returned triangle is clockwise or degenerate, which
    // breaks the rasterizer's edge functions.
    #[test]
    fn all_triangles_ccw_and_nondegenerate() {
        let pts: Vec<Point> = vec![
            [0.0, 0.0],
            [10.0, 0.0],
            [10.0, 10.0],
            [0.0, 10.0],
            [5.0, 5.0],
            [5.0, 0.0],
            [0.0, 5.0],
        ];
        for t in triangulate(&pts) {
            assert!(area(&pts, t) > 1e-9, "bad triangle {t:?}");
        }
    }

    // If this fails: the Delaunay property is violated, producing needle-thin
    // slivers instead of well-shaped facets.
    #[test]
    fn no_point_inside_any_circumcircle() {
        let pts: Vec<Point> = vec![
            [0.0, 0.0],
            [100.0, 0.0],
            [100.0, 80.0],
            [0.0, 80.0],
            [30.0, 20.0],
            [70.0, 55.0],
            [50.0, 40.0],
            [20.0, 65.0],
        ];
        for t in triangulate(&pts) {
            for (i, &p) in pts.iter().enumerate() {
                if t.contains(&i) {
                    continue;
                }
                assert!(
                    !in_circumcircle(pts[t[0]], pts[t[1]], pts[t[2]], p),
                    "point {i} inside circumcircle of {t:?}"
                );
            }
        }
    }
}
