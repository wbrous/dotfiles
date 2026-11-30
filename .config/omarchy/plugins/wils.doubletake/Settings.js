.pragma library

// Stream settings the widget can change. Every field except `audio` is a
// doubletake flag with a closed list of values, so nothing free-form ever
// reaches the daemon's command line.
//
// `audio` is either "output" (doubletake's own output, apps routed to it by
// hand), "monitor" (copy the system default output), or the name of any
// PulseAudio source: a virtual input's monitor ("<sink>.monitor") or a virtual
// output. The last kind runs doubletake with `-audio-source output` and the
// widget loops that source into the doubletake output; it is stored in
// plugin.env as DT_AUDIO_SOURCE.

var fields = [
  { key: "resolution", flag: "-resolution",        options: ["max", "1280x720", "1920x1080"] },
  { key: "fps",        flag: "-fps",               options: ["24", "30", "60"] },
  { key: "bitrate",    flag: "-bitrate",           options: ["0", "4000", "8000", "12000", "20000"] },
  { key: "latency",    flag: "-target-latency-ms", options: ["1000", "250", "150", "100"] },
  { key: "hwaccel",    flag: "-hwaccel",           options: ["auto", "vaapi", "none", "openh264"] },
  { key: "audio",      flag: "-audio-source",      options: ["output", "monitor"] }
]

var defaults = { resolution: "max", fps: "30", bitrate: "12000", latency: "250", hwaccel: "none", audio: "monitor", volume: "70" }

// Names go into a pactl module argument and a double-quoted env value, so
// quotes, backslashes and control characters are refused. The two keywords
// are not source names.
var sourcePattern = /^[^"'\\\u0000-\u001f]{1,120}$/

function copy(settings) {
  var out = {}
  for (var k in settings) out[k] = settings[k]
  return out
}

// A value that is not a string (a setting not initialised yet) is never a source name.
function isSourceName(value) {
  return typeof value === "string" && value !== "output" && value !== "monitor" && sourcePattern.test(value)
}

function isValid(field, value) {
  if (field.key === "audio" && isSourceName(value)) return true
  return field.options.indexOf(value) >= 0
}

// What the daemon is told for a field: a source runs as "output".
function flagValue(field, value) {
  return field.key === "audio" && isSourceName(value) ? "output" : value
}

// The source to loop into the doubletake output, or "" for none.
function audioSource(settings) {
  return isSourceName(settings.audio) ? settings.audio : ""
}

// Contract: `settings` holds a valid value for every field; throws otherwise.
// Returns the flag string stored as DT_ARGS.
function build(settings) {
  var parts = []
  for (var i = 0; i < fields.length; i++) {
    var f = fields[i]
    var value = settings[f.key]
    if (!isValid(f, value)) throw new Error("invalid " + f.key + ": " + value)
    parts.push(f.flag + " " + flagValue(f, value))
  }
  return parts.join(" ")
}

// `volume` is a whole percent 0-100 applied to the doubletake audio output; it
// is not a daemon flag, so it is stored as DT_VOLUME.
function isVolume(value) {
  return typeof value === "string" && /^(100|[1-9]?[0-9])$/.test(value)
}

// Contract: as build(), and `volume` is a valid percent. Returns the full plugin.env file contents.
function envText(settings) {
  if (!isVolume(settings.volume)) throw new Error("invalid volume: " + settings.volume)
  return 'DT_ARGS="' + build(settings) + '"\nDT_AUDIO_SOURCE="' + audioSource(settings) + '"\nDT_VOLUME="' + settings.volume + '"\n'
}

// Reads plugin.env contents. Missing or invalid values fall back to the defaults.
function parse(text) {
  var out = copy(defaults)
  var source = String(text || "")
  for (var i = 0; i < fields.length; i++) {
    var f = fields[i]
    var m = source.match(new RegExp("(?:^|[\\s\"'])" + f.flag + " (\\S+?)(?=[\\s\"']|$)"))
    if (m && f.options.indexOf(m[1]) >= 0) out[f.key] = m[1]
  }
  var a = source.match(/^DT_AUDIO_SOURCE="(.*)"$/m)
  if (out.audio === "output" && a && isSourceName(a[1])) out.audio = a[1]
  var v = source.match(/^DT_VOLUME="(.*)"$/m)
  if (v && isVolume(v[1])) out.volume = v[1]
  return out
}
