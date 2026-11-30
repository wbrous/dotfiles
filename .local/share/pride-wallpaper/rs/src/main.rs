//! Generate a flat-shaded low-poly bisexual-flag wallpaper: hard facet edges,
//! exact antialiasing, sized to the main display.
//!
//! Usage:
//!   pride-wallpaper OUT.png [--seed N] [--size WxH] [--scale N]
//!
//! With no --size the output is the main display's native size times --scale
//! (default 2), read from Hyprland. The top strip behind the Omarchy bar is
//! kept dark enough that the bar's text stays light.

mod bar;
mod delaunay;
mod design;
mod display;
mod raster;
mod rng;

use delaunay::Point;
use rng::Rng;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

/// Wallpapers are rendered at this multiple of the display's native size.
const DEFAULT_SCALE: u32 = 2;

/// Everything `render` produces.
struct Wallpaper {
    width: u32,
    height: u32,
    rgb: Vec<u8>,
}

/// Round a colour scaled by `k` to 8 bits, clamped to 0-255.
fn quantize(rgb: [f64; 3], k: f64) -> [u8; 3] {
    [0, 1, 2].map(|i| (rgb[i] * k).round().clamp(0.0, 255.0) as u8)
}

/// Render a `width` x `height` wallpaper for `seed`.
///
/// Preconditions: width and height are at least 16.
///
/// Postconditions: the triangles tile the frame exactly (areas sum to the frame
/// area), and the top strip's mean luminance is at or below the point (less a
/// safety margin) where Omarchy's bar would switch to dark text. Only facets
/// that reach the strip are darkened to get there, by the largest uniform
/// factor that works; every other facet is untouched.
fn render(
    seed: u64,
    width: u32,
    height: u32,
    bar_text: [f64; 3],
    bar_dark: [f64; 3],
) -> Result<Wallpaper, String> {
    if width < 16 || height < 16 {
        return Err(format!(
            "size {width}x{height} is too small (minimum 16x16)"
        ));
    }
    let strip_rows = bar::bar_strip_rows(height) as f64;
    let p = design::params_for_seed(seed, width, height);
    let pts = design::build_points(seed, &p);
    let tris = delaunay::triangulate(&pts);

    let corners = |t: [usize; 3]| -> [Point; 3] { [pts[t[0]], pts[t[1]], pts[t[2]]] };
    let area = |q: [Point; 3]| {
        ((q[1][0] - q[0][0]) * (q[2][1] - q[0][1]) - (q[1][1] - q[0][1]) * (q[2][0] - q[0][0]))
            .abs()
            / 2.0
    };
    let frame = width as f64 * height as f64;
    let total: f64 = tris.iter().map(|&t| area(corners(t))).sum();
    if (total - frame).abs() > 1e-3 * frame {
        return Err(format!("mesh area {total} != frame {frame}"));
    }

    // Each facet's flat colour before any bar adjustment, and whether it
    // reaches the strip.
    let mut rng = Rng::new(seed.wrapping_add(1));
    let mut bases: Vec<[f64; 3]> = Vec::with_capacity(tris.len());
    let mut in_strip: Vec<bool> = Vec::with_capacity(tris.len());
    let mut strip_areas: Vec<f64> = Vec::with_capacity(tris.len());
    for &t in &tris {
        let q = corners(t);
        let cx = (q[0][0] + q[1][0] + q[2][0]) / 3.0;
        let cy = (q[0][1] + q[1][1] + q[2][1]) / 3.0;
        let base = design::flag_color(design::band_position(cx, cy, &p), &p.stops);
        let shift = design::facet_light(q, &p)
            * (1.0 + rng.uniform(-p.lightness_spread, p.lightness_spread));
        bases.push([base[0] * shift, base[1] * shift, base[2] * shift]);
        in_strip.push(q.iter().any(|v| v[1] < strip_rows));
        strip_areas.push(bar::area_above(q, strip_rows));
    }

    let ceiling = bar::light_text_ceiling(bar_text, bar_dark, bar::BAR_MARGIN);
    let strip_area = width as f64 * strip_rows;
    let colours_for = |k: f64| -> Vec<[u8; 3]> {
        bases
            .iter()
            .zip(&in_strip)
            .map(|(&c, &s)| quantize(c, if s { k } else { 1.0 }))
            .collect()
    };
    let strip_luminance =
        |k: f64| bar::srgb_luminance(bar::strip_mean(&strip_areas, &colours_for(k), strip_area));

    let mut k = 1.0;
    if strip_luminance(1.0) > ceiling {
        // Luminance falls monotonically as k falls: bisect for the largest k that fits.
        let (mut lo, mut hi) = (0.5, 1.0);
        if strip_luminance(lo) > ceiling {
            return Err("cannot reach the bar ceiling even at 50% brightness".into());
        }
        for _ in 0..30 {
            let mid = (lo + hi) / 2.0;
            if strip_luminance(mid) <= ceiling {
                lo = mid
            } else {
                hi = mid
            }
        }
        k = lo;
    }
    let colours = colours_for(k);
    let got = bar::srgb_luminance(bar::strip_mean(&strip_areas, &colours, strip_area));
    if got > ceiling {
        return Err(format!(
            "bar strip luminance {got:.4} > ceiling {ceiling:.4}; bar would flip to dark"
        ));
    }

    let facets: Vec<raster::Facet> = tris
        .iter()
        .zip(&colours)
        .map(|(&t, &colour)| raster::Facet {
            tri: corners(t),
            colour,
        })
        .collect();
    Ok(Wallpaper {
        width,
        height,
        rgb: raster::render(&facets, width as usize, height as usize),
    })
}

/// Write `img` as PNG to a temp file beside `out`, then rename into place, so a
/// reader (the Omarchy shell) never observes a half-written wallpaper.
fn write_atomic(img: &Wallpaper, out: &Path) -> Result<(), String> {
    let name = out
        .file_name()
        .ok_or("output path has no file name")?
        .to_string_lossy();
    let tmp = out.with_file_name(format!(".{name}.tmp"));
    let result = (|| -> Result<(), String> {
        let file =
            std::fs::File::create(&tmp).map_err(|e| format!("create {}: {e}", tmp.display()))?;
        let mut enc = png::Encoder::new(std::io::BufWriter::new(file), img.width, img.height);
        enc.set_color(png::ColorType::Rgb);
        enc.set_depth(png::BitDepth::Eight);
        enc.set_compression(png::Compression::Fast);
        // Sub (each pixel minus its left neighbour) suits flat facets: measured
        // slightly faster and smaller than Up on this image.
        enc.set_filter(png::Filter::Sub);
        let mut w = enc.write_header().map_err(|e| e.to_string())?;
        w.write_image_data(&img.rgb).map_err(|e| e.to_string())?;
        w.finish().map_err(|e| e.to_string())
    })();
    if let Err(e) = result {
        let _ = std::fs::remove_file(&tmp);
        return Err(e);
    }
    std::fs::rename(&tmp, out).map_err(|e| format!("rename to {}: {e}", out.display()))
}

struct Args {
    out: PathBuf,
    seed: Option<u64>,
    size: Option<(u32, u32)>,
    scale: u32,
}

fn parse_size(text: &str) -> Result<(u32, u32), String> {
    let bad = || format!("size must look like 2880x1920, got {text:?}");
    let (w, h) = text
        .to_ascii_lowercase()
        .split_once('x')
        .map(|(a, b)| (a.to_owned(), b.to_owned()))
        .ok_or_else(bad)?;
    let (w, h): (u32, u32) = (w.parse().map_err(|_| bad())?, h.parse().map_err(|_| bad())?);
    if w == 0 || h == 0 {
        return Err(format!("size must be positive, got {text:?}"));
    }
    Ok((w, h))
}

fn parse_args(args: impl Iterator<Item = String>) -> Result<Args, String> {
    let mut out = None;
    let (mut seed, mut size, mut scale) = (None, None, DEFAULT_SCALE);
    let mut it = args;
    while let Some(a) = it.next() {
        let mut value = |flag: &str| it.next().ok_or_else(|| format!("{flag} needs a value"));
        match a.as_str() {
            "--seed" => {
                seed = Some(
                    value("--seed")?
                        .parse()
                        .map_err(|_| "--seed must be a non-negative integer".to_string())?,
                )
            }
            "--size" => size = Some(parse_size(&value("--size")?)?),
            "--scale" => {
                scale = value("--scale")?
                    .parse()
                    .map_err(|_| "--scale must be a whole number".to_string())?;
                if scale < 1 {
                    return Err(format!("--scale must be at least 1, got {scale}"));
                }
            }
            "-h" | "--help" => return Err(USAGE.to_string()),
            _ if a.starts_with("--") => return Err(format!("unknown option {a}\n{USAGE}")),
            _ if out.is_none() => out = Some(PathBuf::from(a)),
            _ => return Err(format!("unexpected argument {a}\n{USAGE}")),
        }
    }
    Ok(Args {
        out: out.ok_or_else(|| USAGE.to_string())?,
        seed,
        size,
        scale,
    })
}

const USAGE: &str = "usage: pride-wallpaper OUT.png [--seed N] [--size WxH] [--scale N]\n  \
    default size: the main display's native size x --scale (default 2)";

/// A seed that differs on every run, without a dependency: the clock's
/// nanoseconds mixed with the process id.
fn fresh_seed() -> u64 {
    let ns = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos() as u64);
    Rng::new(ns ^ u64::from(std::process::id()).rotate_left(32)).next_u64() & 0x7FFF_FFFF
}
/// Worker threads for rendering: the most that still helps.
///
/// Measured on the 5760x3840 image, wall time stops improving at 6 threads
/// (29 ms; 24 threads give 25 ms) while total CPU keeps climbing (96 ms against
/// 163 ms). So use 6, or fewer on a machine with fewer cores. An explicit
/// RAYON_NUM_THREADS wins, for anyone who wants to choose.
const MAX_THREADS: usize = 6;

fn configure_threads() {
    if std::env::var_os("RAYON_NUM_THREADS").is_some() {
        return;
    }
    let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
    // Only fails if a global pool already exists, which cannot happen this early.
    rayon::ThreadPoolBuilder::new()
        .num_threads(cores.min(MAX_THREADS))
        .build_global()
        .expect("global thread pool is built once, before any parallel work");
}

fn run() -> Result<(), String> {
    configure_threads();
    let args = parse_args(std::env::args().skip(1))?;
    let seed = args.seed.unwrap_or_else(fresh_seed);
    let (width, height) = match args.size {
        Some(s) => s,
        None => {
            let (w, h) = display::display_size();
            (
                w.checked_mul(args.scale).ok_or("size overflows")?,
                h.checked_mul(args.scale).ok_or("size overflows")?,
            )
        }
    };
    let theme = std::env::var_os("HOME")
        .map(|h| PathBuf::from(h).join(".local/state/omarchy/current/theme"));
    let (text, dark) = bar::read_bar_colors(theme.as_deref().unwrap_or(Path::new("/nonexistent")));
    let img = render(seed, width, height, text, dark)?;
    write_atomic(&img, &args.out)?;
    println!(
        "wrote {} ({width}x{height}, seed {seed})",
        args.out.display()
    );
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("pride-wallpaper: {e}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const TEXT: [f64; 3] = [176.0, 235.0, 231.0];
    const DARK: [f64; 3] = [20.0, 2.0, 28.0];

    // If this fails: bad sizes are accepted, so the generator would render a
    // zero-sized or garbage image.
    #[test]
    fn parse_size_rejects_bad_input() {
        for bad in ["abc", "1920", "0x100", "-5x10", "1920x", "x10", "1.5x2"] {
            assert!(parse_size(bad).is_err(), "{bad:?}");
        }
        assert_eq!(parse_size("2880x1920"), Ok((2880, 1920)));
        assert_eq!(parse_size("2880X1920"), Ok((2880, 1920)));
    }

    // If this fails: option parsing drops or misreads a flag.
    #[test]
    fn parse_args_reads_every_option() {
        let a = parse_args(
            ["o.png", "--seed", "7", "--size", "100x50", "--scale", "3"]
                .map(String::from)
                .into_iter(),
        )
        .unwrap();
        assert_eq!((a.seed, a.size, a.scale), (Some(7), Some((100, 50)), 3));
        assert!(parse_args(["--scale", "0", "o.png"].map(String::from).into_iter()).is_err());
        assert!(parse_args(["--seed"].map(String::from).into_iter()).is_err());
        assert!(parse_args(["a.png", "b.png"].map(String::from).into_iter()).is_err());
        assert!(parse_args(std::iter::empty()).is_err());
    }

    // If this fails: some seed lets the top strip cross the flip point, so the
    // bar text turns dark on that wallpaper.
    #[test]
    fn bar_strip_stays_under_the_ceiling_for_many_seeds_and_shapes() {
        let ceiling = bar::light_text_ceiling(TEXT, DARK, bar::BAR_MARGIN);
        for (w, h) in [(960, 640), (1280, 720), (700, 1200), (1500, 500)] {
            for seed in 0..25 {
                let img = render(seed, w, h, TEXT, DARK).expect("render");
                let rows = bar::bar_strip_rows(h) as usize;
                let mut sum = [0.0; 3];
                for px in img.rgb[..rows * w as usize * 3].chunks_exact(3) {
                    for i in 0..3 {
                        sum[i] += px[i] as f64;
                    }
                }
                let n = (rows * w as usize) as f64;
                let lum = bar::srgb_luminance([sum[0] / n, sum[1] / n, sum[2] / n]);
                assert!(
                    lum <= ceiling + 5e-4,
                    "seed {seed} {w}x{h}: strip {lum:.4} > {ceiling:.4}"
                );
            }
        }
    }

    // If this fails: the same seed gives a different image, so a wallpaper
    // cannot be reproduced.
    #[test]
    fn same_seed_same_pixels() {
        let a = render(5, 640, 400, TEXT, DARK).unwrap();
        let b = render(5, 640, 400, TEXT, DARK).unwrap();
        assert_eq!(a.rgb, b.rgb);
    }

    // If this fails: seeds do not change the picture, so every theme switch
    // would give the identical wallpaper.
    #[test]
    fn different_seeds_give_different_pixels() {
        let a = render(1, 640, 400, TEXT, DARK).unwrap();
        let b = render(2, 640, 400, TEXT, DARK).unwrap();
        assert_ne!(a.rgb, b.rgb);
    }

    // If this fails: the image is not the requested size, so the wallpaper would
    // be scaled (and its edges softened) by the compositor.
    #[test]
    fn output_is_exactly_the_requested_size() {
        let img = render(3, 801, 457, TEXT, DARK).unwrap();
        assert_eq!(
            (img.width, img.height, img.rgb.len()),
            (801, 457, 801 * 457 * 3)
        );
    }

    // If this fails: tiny sizes panic instead of returning an error.
    #[test]
    fn tiny_sizes_are_an_error_not_a_panic() {
        assert!(render(1, 8, 8, TEXT, DARK).is_err());
    }
}
