.pragma library

// Video & audio effects for the doubletake daemon (`doubletake ctl
// video-adjust ...` and `doubletake ctl eq ...`). All numbers crossing this
// boundary are validated here: out-of-range or non-numeric input is clamped
// to the valid range, never passed through, and formatted with a fixed
// decimal point. The widget persists the state in ~/.config/doubletake/fx.json
// and pushes it to the daemon when it comes online.

var videoFields = [
  { key: "brightness", min: -1,   max: 1,  def: 0, step: 0.01 },
  { key: "contrast",   min: 0,    max: 2,  def: 1, step: 0.01 },
  { key: "saturation", min: 0,    max: 2,  def: 1, step: 0.01 },
  { key: "hue",        min: -1,   max: 1,  def: 0, step: 0.01 },
  { key: "gamma",      min: 0.01, max: 10, def: 1, step: 0.01 }
]

// Centre frequencies (Hz) of the ten equalizer bands, lowest first.
var eqFreqs = [29, 59, 119, 237, 474, 947, 1889, 3770, 7523, 15011]
var eqCount = 10
var eqMin = -24
var eqMax = 12
var eqDef = 0

var defaults = {
  video: { brightness: 0, contrast: 1, saturation: 1, hue: 0, gamma: 1 },
  eq: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
}

var presets = {
  bass:   [6, 5, 4, 2, 1, 0, 0, 0, -1, -2],
  treble: [-2, -1, 0, 0, 0, 0, 1, 2, 4, 6],
  vocal:  [-3, -2, -1, 1, 3, 4, 3, 1, 0, -2]
}
var presetNames = ["bass", "treble", "vocal"]

// Contract: returns a finite number in [min, max]. Non-numeric input
// (NaN, undefined, null, "") yields `fallback`; out-of-range input is
// clamped to the nearer bound. Numeric strings are accepted.
function clampNum(value, min, max, fallback) {
  var n = typeof value === "number" ? value : parseFloat(value)
  if (typeof n !== "number" || !isFinite(n)) return fallback
  if (n < min) return min
  if (n > max) return max
  return n
}

// Contract: returns the value as a plain decimal string with a fixed
// decimal point (e.g. "0.25", "-1.00"). Non-numeric input yields "0.00".
function formatNum(value) {
  return clampNum(value, -1000000, 1000000, 0).toFixed(2)
}

// Contract: `key` is a video field key. Returns its field record, or null.
function videoField(key) {
  for (var i = 0; i < videoFields.length; i++) {
    if (videoFields[i].key === key) return videoFields[i]
  }
  return null
}

// Contract: returns the argv tail for `doubletake ctl video-adjust ...`:
// ["video-adjust", "brightness=..", "contrast=..", ...] in field order.
// Missing or invalid entries fall back to their defaults.
function videoArgv(video) {
  var src = video && typeof video === "object" ? video : {}
  var args = ["video-adjust"]
  for (var i = 0; i < videoFields.length; i++) {
    var f = videoFields[i]
    args.push(f.key + "=" + formatNum(clampNum(src[f.key], f.min, f.max, f.def)))
  }
  return args
}

// Contract: returns the argv tail for `doubletake ctl eq ...`:
// ["eq", G0, ..., G9] with ten gains in band order. Missing or invalid
// entries fall back to 0 dB.
function eqArgv(eq) {
  var args = ["eq"]
  for (var i = 0; i < eqCount; i++) {
    var v = Array.isArray(eq) ? eq[i] : undefined
    args.push(formatNum(clampNum(v, eqMin, eqMax, eqDef)))
  }
  return args
}

// Contract: true when every band is 0 dB (within float noise).
function isFlat(eq) {
  for (var i = 0; i < eqCount; i++) {
    var v = Array.isArray(eq) ? eq[i] : 0
    if (Math.abs(clampNum(v, eqMin, eqMax, 0)) > 0.0001) return false
  }
  return true
}

// Contract: deep copy; mutating the result never touches the input.
function copyFx(fx) {
  var out = { video: {}, eq: [] }
  var src = fx && typeof fx === "object" ? fx : {}
  var sv = src.video && typeof src.video === "object" ? src.video : {}
  for (var i = 0; i < videoFields.length; i++) {
    var f = videoFields[i]
    out.video[f.key] = typeof sv[f.key] === "number" ? sv[f.key] : f.def
  }
  for (var j = 0; j < eqCount; j++) {
    out.eq.push(Array.isArray(src.eq) && typeof src.eq[j] === "number" ? src.eq[j] : eqDef)
  }
  return out
}

// Contract: parses fx.json contents. Anything missing, mistyped, or
// out-of-range falls back to the defaults, so a hand-edited or older file
// never breaks the widget. Never throws.
function parseFx(text) {
  var out = copyFx(defaults)
  var obj = null
  try {
    obj = JSON.parse(String(text))
  } catch (e) {
    return out
  }
  if (!obj || typeof obj !== "object") return out
  var v = obj.video
  if (v && typeof v === "object") {
    for (var i = 0; i < videoFields.length; i++) {
      var f = videoFields[i]
      if (v[f.key] !== undefined) out.video[f.key] = clampNum(v[f.key], f.min, f.max, f.def)
    }
  }
  if (Array.isArray(obj.eq)) {
    for (var j = 0; j < eqCount; j++) out.eq[j] = clampNum(obj.eq[j], eqMin, eqMax, eqDef)
  }
  return out
}

// Contract: serializes the state for fx.json. Values are clamped first, so
// the file always holds valid numbers. Never throws for object input.
function serializeFx(fx) {
  return JSON.stringify(copyFx(fx))
}

// Contract: formats milliseconds as "m:ss" (or "h:mm:ss" past an hour) for
// the player readout. Negative, missing, or non-numeric input is "0:00".
function formatTime(ms) {
  var total = Math.floor(clampNum(ms, 0, 86400000, 0) / 1000)
  var s = total % 60
  var m = Math.floor(total / 60) % 60
  var h = Math.floor(total / 3600)
  function pad(x) { return (x < 10 ? "0" : "") + x }
  return h > 0 ? h + ":" + pad(m) + ":" + pad(s) : m + ":" + pad(s)
}
