//! Keeping Omarchy's top bar text light.
//!
//! With a transparent bar, Omarchy's `omarchy-bar-text-color` samples the mean
//! colour of the wallpaper strip behind the bar and picks whichever of two
//! colours (the light bar text, or the dark theme background) contrasts more.
//! Above a certain strip luminance the bar flips to dark. This module finds
//! that point and measures a wallpaper's strip so the generator can stay under it.

use crate::delaunay::Point;
use std::path::Path;

/// Back off 12% from the flip point so the strip stays reliably on the light side.
pub const BAR_MARGIN: f64 = 0.12;
/// The strip's height as a fraction of the frame: about twice the bar's real
/// height (4.2% = 80 of 1920 rows), so it covers the same part of the screen
/// however large the wallpaper is rendered.
pub const BAR_STRIP_FRACTION: f64 = 0.042;

/// The Pride theme's bar colours, used when no theme state is readable.
const FALLBACK_TEXT: &str = "#b0ebe7";
const FALLBACK_DARK: &str = "#14021c";

/// How many top rows of a `height`-tall wallpaper the bar's colour test covers.
pub fn bar_strip_rows(height: u32) -> u32 {
    ((height as f64 * BAR_STRIP_FRACTION).round() as u32).max(8)
}

/// WCAG relative luminance of an sRGB colour given as 0-255 values.
pub fn srgb_luminance(rgb: [f64; 3]) -> f64 {
    let lin = |c: f64| {
        let c = c / 255.0;
        if c <= 0.03928 {
            c / 12.92
        } else {
            ((c + 0.055) / 1.055).powf(2.4)
        }
    };
    0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])
}

/// Parse "#rrggbb". Returns None for anything else.
pub fn parse_hex(s: &str) -> Option<[f64; 3]> {
    let h = s.strip_prefix('#')?;
    if h.len() != 6 || !h.is_ascii() {
        return None;
    }
    let ch = |i: usize| u8::from_str_radix(&h[i..i + 2], 16).ok().map(f64::from);
    Some([ch(0)?, ch(2)?, ch(4)?])
}

/// Highest strip luminance at which Omarchy still picks the LIGHT bar text.
///
/// The two contrast ratios, (Lt+.05)/(L+.05) for the light text and
/// (L+.05)/(Ld+.05) for the dark colour, are equal at
/// L* = sqrt((Lt+.05)(Ld+.05)) - .05; above it the bar flips to the dark
/// colour. `margin` in [0, 1) backs off from L*.
pub fn light_text_ceiling(text: [f64; 3], dark: [f64; 3], margin: f64) -> f64 {
    assert!((0.0..1.0).contains(&margin));
    let (lt, ld) = (srgb_luminance(text), srgb_luminance(dark));
    (((lt + 0.05) * (ld + 0.05)).sqrt() - 0.05) * (1.0 - margin)
}

/// The active theme's (bar text, bar dark) colours: `[bar] text` from its
/// shell.toml and the theme `background` from colors.toml. Falls back to the
/// Pride theme's values when the theme state is missing or malformed.
pub fn read_bar_colors(theme_dir: &Path) -> ([f64; 3], [f64; 3]) {
    let read = |file: &str, table: Option<&str>, key: &str| -> Option<[f64; 3]> {
        let doc: toml::Table = std::fs::read_to_string(theme_dir.join(file))
            .ok()?
            .parse()
            .ok()?;
        let value = match table {
            Some(t) => doc.get(t)?.as_table()?.get(key)?,
            None => doc.get(key)?,
        };
        parse_hex(value.as_str()?)
    };
    (
        read("shell.toml", Some("bar"), "text")
            .unwrap_or_else(|| parse_hex(FALLBACK_TEXT).expect("valid fallback")),
        read("colors.toml", None, "background")
            .unwrap_or_else(|| parse_hex(FALLBACK_DARK).expect("valid fallback")),
    )
}

/// Area of triangle `t` that lies within the rows y in [0, rows].
///
/// The strip is a full-width horizontal band, so this clips the triangle by a
/// single half-plane (y <= rows) and takes the polygon area.
pub fn area_above(t: [Point; 3], rows: f64) -> f64 {
    let mut poly: Vec<Point> = Vec::with_capacity(4);
    for i in 0..3 {
        let (a, b) = (t[i], t[(i + 1) % 3]);
        let (ia, ib) = (a[1] <= rows, b[1] <= rows);
        if ia {
            poly.push(a);
        }
        if ia != ib {
            let f = (rows - a[1]) / (b[1] - a[1]);
            poly.push([a[0] + (b[0] - a[0]) * f, rows]);
        }
    }
    let n = poly.len();
    if n < 3 {
        return 0.0;
    }
    let mut s = 0.0;
    for i in 0..n {
        let (a, b) = (poly[i], poly[(i + 1) % n]);
        s += a[0] * b[1] - b[0] * a[1];
    }
    s.abs() / 2.0
}

/// Mean colour of the strip y in [0, rows], from each facet's colour and the
/// exact area it covers there. This equals the mean of the rendered pixels
/// (coverages sum to 1), but costs a few multiplications per facet instead of
/// painting, so the brightness search is nearly free.
///
/// Precondition: `areas` and `colours` have one entry per facet; the facets
/// tile the strip, so the areas sum to width x rows.
pub fn strip_mean(areas: &[f64], colours: &[[u8; 3]], strip_area: f64) -> [f64; 3] {
    assert_eq!(areas.len(), colours.len());
    let mut sum = [0.0; 3];
    for (a, c) in areas.iter().zip(colours) {
        for k in 0..3 {
            sum[k] += a * c[k] as f64;
        }
    }
    [
        sum[0] / strip_area,
        sum[1] / strip_area,
        sum[2] / strip_area,
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    // If this fails: the luminance formula is wrong, so every bar decision is off.
    #[test]
    fn luminance_of_black_white_and_pride_text() {
        assert!(srgb_luminance([0.0; 3]).abs() < 1e-12);
        assert!((srgb_luminance([255.0; 3]) - 1.0).abs() < 1e-12);
        let lt = srgb_luminance(parse_hex("#b0ebe7").unwrap());
        assert!((lt - 0.7442).abs() < 5e-4, "{lt}");
    }

    // If this fails: the flip point drifted from the value measured against the
    // real omarchy-bar-text-color script (0.1547 for the Pride colours).
    #[test]
    fn ceiling_matches_the_measured_flip_point() {
        let (t, d) = (parse_hex("#b0ebe7").unwrap(), parse_hex("#14021c").unwrap());
        assert!((light_text_ceiling(t, d, 0.0) - 0.1547).abs() < 5e-4);
        assert!((light_text_ceiling(t, d, 0.12) - 0.1361).abs() < 5e-4);
    }

    // If this fails: malformed colours are accepted and silently misread.
    #[test]
    fn parse_hex_rejects_bad_input() {
        for bad in ["b0ebe7", "#b0ebe", "#b0ebe7f", "#gggggg", "", "#é0ebe7"] {
            assert!(parse_hex(bad).is_none(), "{bad:?}");
        }
        assert_eq!(parse_hex("#ff0080"), Some([255.0, 0.0, 128.0]));
    }

    // If this fails: a missing theme directory crashes the hook instead of
    // falling back to the Pride colours.
    #[test]
    fn missing_theme_falls_back() {
        let (t, d) = read_bar_colors(Path::new("/nonexistent/theme"));
        assert_eq!(t, parse_hex("#b0ebe7").unwrap());
        assert_eq!(d, parse_hex("#14021c").unwrap());
    }

    // If this fails: strip rows do not scale with the wallpaper, so a larger
    // render measures too thin a strip and the bar guarantee silently weakens.
    #[test]
    fn strip_rows_scale_with_height() {
        assert_eq!(bar_strip_rows(1920), 81);
        assert_eq!(bar_strip_rows(3840), 161);
        assert_eq!(bar_strip_rows(10), 8);
    }

    // If this fails: the area of a triangle inside the strip is wrong, so the
    // analytic strip mean disagrees with the rendered pixels.
    #[test]
    fn area_above_clips_correctly() {
        let t = [[0.0, 0.0], [10.0, 0.0], [0.0, 10.0]]; // area 50
        assert!((area_above(t, 100.0) - 50.0).abs() < 1e-9); // fully inside
        assert!((area_above(t, 0.0)).abs() < 1e-9); // touches only the top edge
        assert!((area_above(t, 5.0) - 37.5).abs() < 1e-9); // 50 - the 12.5 corner below y=5
        assert!((area_above([[0.0, 20.0], [5.0, 30.0], [9.0, 25.0]], 10.0)).abs() < 1e-9); // fully below
    }
}
