//! Native pixel size of the main display, asked of Hyprland.
//!
//! "Main" is the first monitor Hyprland lists, which is the one Omarchy's own
//! bar-colour script samples, so both agree.

use std::path::PathBuf;

/// Used when Hyprland cannot be asked: a hook must always leave a usable wallpaper.
pub const FALLBACK_SIZE: (u32, u32) = (3840, 2160);

/// Apply a monitor's `transform` to its reported size.
///
/// Hyprland transforms 1, 3, 5 and 7 are quarter-turn rotations, which swap
/// width and height; 0, 2, 4 and 6 do not. The wallpaper must match what the
/// screen shows.
pub fn oriented_size(width: u32, height: u32, transform: i64) -> (u32, u32) {
    if transform.rem_euclid(2) == 1 {
        (height, width)
    } else {
        (width, height)
    }
}

/// Parse the output of `hyprctl monitors -j` into the first monitor's oriented
/// size. None when the JSON is malformed, empty, or the size is not positive.
pub fn parse_monitors(json: &str) -> Option<(u32, u32)> {
    let doc: serde_json::Value = serde_json::from_str(json).ok()?;
    let monitor = doc.as_array()?.first()?;
    let dim = |k: &str| {
        monitor
            .get(k)?
            .as_i64()?
            .try_into()
            .ok()
            .filter(|&v: &u32| v > 0)
    };
    let transform = monitor.get("transform")?.as_i64()?;
    Some(oriented_size(dim("width")?, dim("height")?, transform))
}

/// The session's runtime directory: $XDG_RUNTIME_DIR, else /run/user/<uid>
/// where the uid is the owner of /proc/self (this process's own user).
fn runtime_dir() -> Option<PathBuf> {
    if let Some(dir) = std::env::var_os("XDG_RUNTIME_DIR") {
        return Some(PathBuf::from(dir));
    }
    use std::os::unix::fs::MetadataExt;
    let uid = std::fs::metadata("/proc/self").ok()?.uid();
    Some(PathBuf::from(format!("/run/user/{uid}")))
}

/// The newest Hyprland instance under the runtime dir, for when this process
/// was not started from inside the session (a detached hook, an agent shell).
fn newest_instance_signature() -> Option<String> {
    std::fs::read_dir(runtime_dir()?.join("hypr"))
        .ok()?
        .filter_map(|e| e.ok())
        .filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.file_name())))
        .max_by_key(|(t, _)| *t)
        .map(|(_, name)| name.to_string_lossy().into_owned())
}

/// Ask Hyprland's IPC socket for the monitor list as JSON.
///
/// This is what `hyprctl monitors -j` does, minus the process spawn (about 4 ms
/// against 0.05 ms): connect to `<runtime>/hypr/<signature>/.socket.sock`, send
/// `j/monitors`, read until the compositor closes the connection. A 2 second
/// limit on each step keeps a wedged compositor from hanging the caller.
fn query_monitors_json() -> Option<String> {
    use std::io::{Read, Write};
    use std::os::unix::net::UnixStream;
    use std::time::Duration;

    let signature = match std::env::var("HYPRLAND_INSTANCE_SIGNATURE") {
        Ok(s) if !s.is_empty() => s,
        _ => newest_instance_signature()?,
    };
    let socket = runtime_dir()?
        .join("hypr")
        .join(signature)
        .join(".socket.sock");
    let mut stream = UnixStream::connect(socket).ok()?;
    let limit = Some(Duration::from_secs(2));
    stream.set_read_timeout(limit).ok()?;
    stream.set_write_timeout(limit).ok()?;
    stream.write_all(b"j/monitors").ok()?;
    let mut reply = String::new();
    stream.read_to_string(&mut reply).ok()?;
    Some(reply)
}

/// Native pixel size of the main display right now, or FALLBACK_SIZE when it
/// cannot be determined.
pub fn display_size() -> (u32, u32) {
    query_monitors_json()
        .and_then(|json| parse_monitors(&json))
        .unwrap_or(FALLBACK_SIZE)
}

#[cfg(test)]
mod tests {
    use super::*;

    // If this fails: rotated monitors get a wallpaper of the wrong shape.
    #[test]
    fn quarter_turns_swap_and_others_do_not() {
        for t in [0, 2, 4, 6] {
            assert_eq!(oriented_size(2880, 1920, t), (2880, 1920), "transform {t}");
        }
        for t in [1, 3, 5, 7] {
            assert_eq!(oriented_size(2880, 1920, t), (1920, 2880), "transform {t}");
        }
    }

    // If this fails: the real hyprctl output is misread and the wallpaper is
    // generated at the wrong size.
    #[test]
    fn parses_the_first_monitor() {
        let json = r#"[{"name":"eDP-1","width":2880,"height":1920,"transform":0},
                       {"name":"HDMI-A-1","width":3840,"height":2160,"transform":0}]"#;
        assert_eq!(parse_monitors(json), Some((2880, 1920)));
    }

    // If this fails: bad output is accepted as a size instead of triggering the
    // fallback, so a hook could render a zero-sized or garbage image.
    #[test]
    fn rejects_unusable_output() {
        for bad in [
            "",
            "not json",
            "[]",
            "{}",
            r#"[{"width":0,"height":0,"transform":0}]"#,
            r#"[{"width":-5,"height":10,"transform":0}]"#,
            r#"[{"width":100,"height":100}]"#,
        ] {
            assert_eq!(parse_monitors(bad), None, "{bad:?}");
        }
    }
}
