// Run with: bun tests/playback.test.mjs
import { readFileSync } from "fs"
import { fileURLToPath } from "url"
const path = fileURLToPath(new URL("../Playback.js", import.meta.url))
const src = readFileSync(path, "utf8").replace(/^\.pragma library/m, "")
const P = new Function(src + "; return { normalizeSource, displayName, videoExtensions }")()
const assert = (c, m) => { if (!c) throw new Error(m) }
const home = "/home/wils"

// If this fails: a valid file or URL is rejected, so Play never starts.
assert(P.normalizeSource("/home/wils/Videos/a b.mp4", home) === "/home/wils/Videos/a b.mp4", "absolute path with spaces")
assert(P.normalizeSource("  https://example.com/v.m3u8  ", home) === "https://example.com/v.m3u8", "url is trimmed")
assert(P.normalizeSource("~/Videos/a.mp4", home) === "/home/wils/Videos/a.mp4", "tilde expands")

// If this fails: text that doubletake would read as a flag, or a relative path
// that resolves against the daemon's cwd, reaches `ctl play`.
for (const bad of ["", "   ", "-h", "--socket /tmp/x", "Videos/a.mp4", "file:///a.mp4", "ftp://x/y", "https://a b", "/a\nb", "/a\u0000b", undefined, null])
  assert(P.normalizeSource(bad, home) === "", "must reject " + JSON.stringify(bad))

// If this fails: ~ is expanded against an empty home and yields a root-level path.
assert(P.normalizeSource("~/a.mp4", "") === "", "tilde without home is rejected")

// If this fails: the chosen file is shown as an empty label.
assert(P.displayName("/home/wils/Videos/a.mp4") === "a.mp4", "base name")
assert(P.displayName("https://x.com/") === "https://x.com/", "trailing slash falls back to full source")
assert(!P.videoExtensions.includes("."), "extensions are given without dots")
console.log("ok")
