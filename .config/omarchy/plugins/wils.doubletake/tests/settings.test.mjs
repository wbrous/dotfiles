// Run with: bun tests/settings.test.mjs
import { readFileSync } from "fs"
import { fileURLToPath } from "url"
const path = fileURLToPath(new URL("../Settings.js", import.meta.url))
const src = readFileSync(path, "utf8").replace(/^\.pragma library/m, "")
const S = new Function(src + "; return { fields, defaults, build, parse, copy, envText }")()
const assert = (c, m) => { if (!c) throw new Error(m) }
const d = S.defaults
// If this fails: the flag string written for the daemon drifted from what the service expects
assert(S.build(d) === "-resolution max -fps 30 -bitrate 12000 -target-latency-ms 250 -hwaccel none -audio-source monitor", "build default")
// If this fails: a saved setting is lost or changed on reload
for (const f of S.fields) for (const o of f.options) { const s = S.copy(d); s[f.key] = o; assert(S.parse(S.envText(s))[f.key] === o, "roundtrip " + f.key + o) }
// If this fails: a chosen virtual input is not remembered, or runs doubletake in the wrong audio mode
const vin = "Music Virtual Input (Pulse).monitor"
const s2 = { ...d, audio: vin }
assert(S.build(s2).endsWith("-audio-source output"), "virtual input runs as output")
assert(S.parse(S.envText(s2)).audio === vin, "virtual input roundtrip")
// If this fails: an unlisted or injection-shaped value reaches the command line
for (const bad of [{ hwaccel: "x; rm -rf" }, { audio: 'a".monitor' }, { audio: "x\n.monitor" }, { audio: "monitor\u0000" }, { fps: "999" }]) {
  let threw = false; try { S.build({ ...d, ...bad }) } catch { threw = true }
  assert(threw, "build must reject " + JSON.stringify(bad))
}
// If this fails: a missing or garbage env file leaves the widget without valid settings
assert(JSON.stringify(S.parse("")) === JSON.stringify(d), "empty -> defaults")
assert(S.parse("-fps 999").fps === "30", "unlisted fps -> default")
// If this fails: an env file written before latency/audio-source existed breaks loading
assert(S.parse('DT_ARGS="-resolution max -fps 30 -bitrate 12000 -hwaccel none -audio-source output"').latency === "250", "old env")
console.log("ok")
// If this fails: a virtual output (a source with no ".monitor" suffix) cannot be chosen, or a keyword is mistaken for a source name
const vout = "Stream Virtual Out (Pulse)"
assert(S.build({ ...d, audio: vout }).endsWith("-audio-source output"), "virtual output runs as output")
assert(S.parse(S.envText({ ...d, audio: vout })).audio === vout, "virtual output roundtrip")
assert(S.build({ ...d, audio: "monitor" }).endsWith("-audio-source monitor"), "monitor keyword stays a keyword")
console.log("ok 2")
// If this fails: an unset audio setting is treated as a source named "undefined" and breaks the dropdown labels
const T = new Function(src + "; return { isSourceName }")()
assert(T.isSourceName(undefined) === false && T.isSourceName(null) === false, "non-strings are not source names")
console.log("ok 3")
// If this fails: the volume is lost on reload, or an out-of-range value gets written to the env file
const V = new Function(src + "; return { isVolume, envText, parse, defaults, copy }")()
for (const ok of ["0", "1", "70", "100"]) assert(V.isVolume(ok), "valid volume " + ok)
for (const bad of ["", "-1", "101", "1000", "7.5", "07", "abc", undefined, 70]) assert(!V.isVolume(bad), "invalid volume " + bad)
for (const v of ["0", "55", "100"]) assert(V.parse(V.envText({ ...V.defaults, volume: v })).volume === v, "volume roundtrip " + v)
let t = false; try { V.envText({ ...V.defaults, volume: "150" }) } catch { t = true }
assert(t, "envText must reject volume 150")
assert(V.parse('DT_ARGS="-fps 30"\nDT_VOLUME="999"\n').volume === V.defaults.volume, "bad volume -> default")
console.log("ok 4")

// If this fails: the 1 s latency choice is rejected on load and silently reset to 250 ms
assert(S.parse('DT_ARGS="-resolution max -fps 30 -bitrate 12000 -target-latency-ms 1000 -hwaccel none -audio-source output"').latency === "1000", "1s latency roundtrip")
console.log("ok 1s latency")
