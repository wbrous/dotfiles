// Run with: bun tests/fx.test.mjs
import { readFileSync } from "fs"
import { fileURLToPath } from "url"
const path = fileURLToPath(new URL("../Fx.js", import.meta.url))
const src = readFileSync(path, "utf8").replace(/^\.pragma library/m, "")
const F = new Function(src + "; return { videoFields, eqFreqs, eqCount, eqMin, eqMax, eqDef, defaults, presets, presetNames, clampNum, formatNum, videoField, videoArgv, eqArgv, isFlat, copyFx, parseFx, serializeFx, formatTime }")()
const assert = (c, m) => { if (!c) throw new Error(m) }

// If this fails: the field table drifted from the `doubletake ctl video-adjust` contract
assert(F.videoFields.length === 5, "five video fields")
assert(F.videoFields.map(f => f.key).join(",") === "brightness,contrast,saturation,hue,gamma", "field order")
// If this fails: the EQ band table drifted from the `doubletake ctl eq` contract
assert(F.eqCount === 10 && F.eqFreqs.length === 10, "ten eq bands")
assert(F.eqFreqs.join(",") === "29,59,119,237,474,947,1889,3770,7523,15011", "band frequencies")
assert(F.eqMin === -24 && F.eqMax === 12 && F.eqDef === 0, "eq range")

// If this fails: out-of-range or non-numeric input reaches the daemon command line
assert(F.clampNum(0.5, -1, 1, 0) === 0.5, "in range passes through")
assert(F.clampNum(5, -1, 1, 0) === 1 && F.clampNum(-5, -1, 1, 0) === -1, "clamps to bounds")
assert(F.clampNum("0.25", -1, 1, 0) === 0.25, "numeric strings accepted")
for (const bad of [NaN, undefined, null, "", "abc", Infinity, -Infinity]) assert(F.clampNum(bad, -1, 1, 7) === 7, "non-numeric -> fallback " + String(bad))

// If this fails: the daemon receives a number format it cannot parse
assert(F.formatNum(0.25) === "0.25", "plain decimal")
assert(F.formatNum(1) === "1.00", "fixed decimal point")
assert(F.formatNum(-1) === "-1.00", "negative fixed")
assert(F.formatNum("abc") === "0.00", "garbage -> 0.00")
assert(F.formatNum(0.125) === "0.13" || F.formatNum(0.125) === "0.12", "rounds to two places")

// If this fails: `video-adjust` gets the wrong keys, order, or defaults
assert(JSON.stringify(F.videoArgv({ brightness: 0.25, contrast: 1, saturation: 1, hue: 0, gamma: 1 }))
  === JSON.stringify(["video-adjust", "brightness=0.25", "contrast=1.00", "saturation=1.00", "hue=0.00", "gamma=1.00"]), "video argv")
assert(JSON.stringify(F.videoArgv({})) === JSON.stringify(["video-adjust", "brightness=0.00", "contrast=1.00", "saturation=1.00", "hue=0.00", "gamma=1.00"]), "video argv defaults")
assert(JSON.stringify(F.videoArgv({ brightness: 99, gamma: -5 })) === JSON.stringify(["video-adjust", "brightness=1.00", "contrast=1.00", "saturation=1.00", "hue=0.00", "gamma=0.01"]), "video argv clamps")
// If this fails: an unknown video key is looked up and crashes the slider handler
assert(F.videoField("hue") !== null && F.videoField("hue").min === -1, "field lookup")
assert(F.videoField("bogus") === null, "unknown key -> null")

// If this fails: `eq` gets the wrong number of gains or unclamped values
assert(JSON.stringify(F.eqArgv([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
  === JSON.stringify(["eq", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "0.00"]), "eq argv")
assert(F.eqArgv([99, -99])[1] === "12.00" && F.eqArgv([99, -99])[2] === "-24.00", "eq argv clamps")
assert(F.eqArgv("nope").length === 11 && F.eqArgv([])[5] === "0.00", "eq argv fallbacks")
// If this fails: a flat EQ is not recognised, so Reset never lights up correctly
assert(F.isFlat([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) === true, "zeros are flat")
assert(F.isFlat([0, 0, 0, 0, 0, 1, 0, 0, 0, 0]) === false, "boost is not flat")
assert(F.isFlat(undefined) === true, "missing eq counts as flat")

// If this fails: a saved state leaks between loads because the copy shares references
const c = F.copyFx(F.defaults)
c.video.brightness = 0.5; c.eq[0] = 6
assert(F.defaults.video.brightness === 0 && F.defaults.eq[0] === 0, "copy is deep")

// If this fails: a missing or garbage fx.json leaves the widget without valid effects
assert(JSON.stringify(F.parseFx("")) === JSON.stringify(F.defaults), "empty -> defaults")
assert(JSON.stringify(F.parseFx("not json")) === JSON.stringify(F.defaults), "garbage -> defaults")
assert(JSON.stringify(F.parseFx(null)) === JSON.stringify(F.defaults), "null -> defaults")
// If this fails: a hand-edited fx.json with bad values breaks the sliders or the daemon call
const parsed = F.parseFx(JSON.stringify({ video: { brightness: 99, contrast: "bad", hue: -0.5 }, eq: [6, "x", 99] }))
assert(parsed.video.brightness === 1 && parsed.video.contrast === 1 && parsed.video.hue === -0.5, "video fallbacks")
assert(parsed.eq[0] === 6 && parsed.eq[1] === 0 && parsed.eq[2] === 12, "eq fallbacks")
assert(parsed.eq.length === 10, "eq padded to ten")
// If this fails: a valid saved look is lost or changed on reload
const saved = { video: { brightness: 0.25, contrast: 1.5, saturation: 0.75, hue: -0.25, gamma: 2.2 }, eq: [1, 2, 3, 4, 5, 4, 3, 2, 1, 0] }
assert(JSON.stringify(F.parseFx(F.serializeFx(saved))) === JSON.stringify(saved), "serialize roundtrip")

// If this fails: every preset cannot be sent as-is to `doubletake ctl eq`
for (const name of F.presetNames) {
  const p = F.presets[name]
  assert(Array.isArray(p) && p.length === 10, "preset length " + name)
  assert(F.eqArgv(p).length === 11, "preset argv " + name)
}
// If this fails: a "flat" preset is offered again; the reset button is the way back to flat
assert(!F.presetNames.includes("flat") && !("flat" in F.presets), "no flat preset")
for (const name of F.presetNames) assert(!F.isFlat(F.presets[name]), "preset " + name + " changes the sound")

// If this fails: the player shows a wrong or empty elapsed/total time
assert(F.formatTime(0) === "0:00", "zero")
assert(F.formatTime(65000) === "1:05", "minutes")
assert(F.formatTime(3723000) === "1:02:03", "hours")
assert(F.formatTime(59999) === "0:59", "floors seconds")
for (const bad of [-1000, NaN, undefined, null, "x"]) assert(F.formatTime(bad) === "0:00", "bad time " + String(bad))
console.log("ok")
