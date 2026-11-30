.pragma library

// Playing a video file (or stream URL) on a receiver with `doubletake ctl play`.
// The source is handed to doubletake as one argv element, never through a
// shell string, but it must still never look like a flag, so only absolute
// paths and http(s) URLs are accepted.

// Extensions offered by the file chooser (space separated, no dots).
var videoExtensions = "mp4 mkv mov webm avi m4v ts mpg mpeg"

var urlPattern = /^https?:\/\/[^\s\u0000-\u001f]+$/i
var pathPattern = /^\/[^\u0000-\u001f]*$/

// Contract: `text` is whatever the user typed or picked; `home` is the user's
// home directory without a trailing slash. Returns the value to pass to
// `doubletake ctl play`: an absolute path (a leading "~/" is expanded) or an
// http(s) URL. Returns "" for anything else (empty, relative, flag-like, with
// control characters).
function normalizeSource(text, home) {
  var value = String(text === undefined || text === null ? "" : text).trim()
  if (value.indexOf("~/") === 0 && home) value = home + value.slice(1)
  return urlPattern.test(value) || pathPattern.test(value) ? value : ""
}

// The base name shown for a picked file, or the URL itself.
function displayName(source) {
  var parts = String(source).split("/")
  return parts[parts.length - 1] || String(source)
}
