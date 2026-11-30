import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Settings.js" as Settings
import "Playback.js" as Playback
import "Fx.js" as Fx

// Bar indicator and popup for the doubletake AirPlay daemon, driven through
// `doubletake ctl` (argv arrays only). Daemon-supplied text is length-capped,
// stripped of control characters and shown as plain text. Stream settings are
// stored in ~/.config/doubletake/plugin.env as DT_ARGS, which the user service
// reads (see README.md).
BarWidget {
  id: root
  moduleName: "wils.doubletake"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // `doubletake ctl` is the control client (there is no separate doubletake-ctl binary since v0.7).
  readonly property string ctl: "doubletake"
  readonly property int maxItems: 32
  readonly property int maxTextLength: 64
  // Receiver addresses go to doubletake ctl as an argument; only accept plain IP literals.
  readonly property var addressPattern: /^[0-9A-Fa-f:.]{3,45}$/
  readonly property string envPath: Quickshell.env("HOME") + "/.config/doubletake/plugin.env"

  property bool online: false
  property var streams: []
  property var devices: []
  property bool scanning: false
  property bool popupOpen: false
  property var settings: Settings.copy(Settings.defaults)
  property string expandedSetting: ""
  // A setting change is restarting the daemon; true until it answers again.
  property bool applying: false
  property bool restartIssued: false
  property string notice: ""
  readonly property int applyTimeoutMs: 10000
  property var virtualSources: []
  // loopback.sh keeps one loopback from the chosen source into the doubletake output.
  readonly property string loopbackScript: Qt.resolvedUrl("loopback.sh").toString().replace(/^file:\/\//, "")
  property bool loopbackRerun: false
  // Playing a video file on a receiver (`doubletake ctl play`), started from
  // that receiver's row.
  property string playTarget: ""
  property string playError: ""
  readonly property string homeDir: Quickshell.env("HOME")
  // Video & audio effects (Fx.js), stored in ~/.config/doubletake/fx.json and
  // pushed to the daemon while it is online. fxLoaded guards the push until
  // the file has been read, so startup never overwrites the daemon with defaults.
  readonly property string fxPath: Quickshell.env("HOME") + "/.config/doubletake/fx.json"
  property var fx: Fx.copyFx(Fx.defaults)
  property bool fxLoaded: false
  // Video & Audio section in the popup; collapsed until the Settings button opens it.
  property bool fxOpen: false
  // A send in flight collapses into the latest value, like applyVolume.
  property bool fxVideoDirty: false
  property bool fxEqDirty: false
  // The playback the player window was closed for ("ip|source"); "" reopens it.
  property string playerHiddenFor: ""

  readonly property bool ready: online && !applying
  readonly property string desiredSource: streaming ? Settings.audioSource(settings) : ""

  readonly property var streamingStreams: streams.filter(function(s) { return s.state === "streaming" })
  readonly property bool streaming: streamingStreams.length > 0
  readonly property bool allMuted: streams.length > 0 && streams.every(function(s) { return s.muted })
  readonly property var pinStream: streams.find(function(s) { return s.state === "pin_required" }) || null
  readonly property string subtitle: !online ? strings.t("subtitle.offline")
    : pinStream ? strings.t("subtitle.pin").arg(pinStream.name)
    : streaming ? strings.t("subtitle.streaming").arg(streamingStreams.map(function(s) { return s.name }).join(", "))
    : strings.t("subtitle.idle")

  // The file playback the floating player controls: a streaming stream with a
  // non-empty media_source. Streams are rebuilt on every status poll, so this
  // is re-derived, never stored.
  readonly property var mediaStream: streams.find(function(s) { return s.state === "streaming" && s.mediaSource !== "" }) || null
  readonly property string mediaKey: mediaStream ? mediaStream.ip + "|" + mediaStream.mediaSource : ""
  readonly property bool playerVisible: mediaStream !== null && playerHiddenFor !== mediaKey
  // A new playback reopens the player, even one closed before.
  onMediaKeyChanged: playerHiddenFor = ""

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() { popupOpen = false; expandedSetting = "" }

  function clean(value) {
    return String(value === undefined || value === null ? "" : value).replace(/[\u0000-\u001f]/g, " ").slice(0, maxTextLength)
  }
  // Like clean(), but for media_source: paths and URLs can legitimately run
  // longer than a device name, so the cap is roomier. Control characters are
  // still stripped and the text is shown as plain text.
  function cleanPath(value) {
    var controls = "[" + String.fromCharCode(0) + "-" + String.fromCharCode(31) + "]"
    return String(value === undefined || value === null ? "" : value).replace(new RegExp(controls, "g"), " ").slice(0, 512)
  }

  function parse(text) {
    try {
      var obj = JSON.parse(text)
      return obj && typeof obj === "object" ? obj : null
    } catch (e) {
      return null
    }
  }

  function applyStatus(text) {
    var resp = parse(text)
    if (!resp) { online = false; streams = []; return }
    online = true
    if (applying && restartIssued) finishApply()
    if (!applying) notice = ""
    var out = []
    var list = Array.isArray(resp.streams) ? resp.streams.slice(0, maxItems) : []
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      var ip = String(s.device_ip || "")
      if (!addressPattern.test(ip)) continue
      var pos = Number(s.position_ms)
      var dur = Number(s.duration_ms)
      out.push({ name: clean(s.device) || ip, ip: ip, state: clean(s.state), muted: s.audio_muted === true,
                 credential: s.credential_kind === "password" ? "password" : "pin",
                 mediaSource: cleanPath(s.media_source),
                 positionMs: isFinite(pos) && pos >= 0 ? Math.floor(pos) : 0,
                 durationMs: isFinite(dur) && dur > 0 ? Math.floor(dur) : 0,
                 paused: s.paused === true })
    }
    streams = out
  }

  // Sends the PIN or password the receiver is waiting for. It goes to
  // doubletake ctl as one argument, never through a shell.
  function submitPin(value) {
    if (value === "" || pinStream === null) return
    control(["pin", value])
  }

  // A receiver waiting for a PIN needs the user now, so bring the popup up.
  onPinStreamChanged: if (pinStream !== null) popupOpen = true

  function applyDevices(text) {
    var resp = parse(text)
    var out = []
    var list = resp && Array.isArray(resp.devices) ? resp.devices.slice(0, maxItems) : []
    for (var i = 0; i < list.length; i++) {
      var ip = String(list[i].ip || "")
      if (!addressPattern.test(ip)) continue
      out.push({ name: clean(list[i].name) || ip, model: clean(list[i].model), ip: ip })
    }
    devices = out
  }

  function streamFor(ip) {
    return streams.find(function(s) { return s.ip === ip }) || null
  }

  function statusFor(ip) {
    var s = streamFor(ip)
    return s ? s.state : ""
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function scan() {
    if (scanProc.running) return
    scanning = true
    scanProc.running = true
  }

  function refreshSources() {
    if (!sourcesProc.running) sourcesProc.running = true
  }

  // The daemon's cached receiver list; cheap, so it can run every tick while open.
  function pollDevices() {
    if (!devicesProc.running && !scanProc.running) devicesProc.running = true
  }

  function control(args) {
    actionProc.command = [root.ctl, "ctl"].concat(args)
    actionProc.running = false
    actionProc.running = true
  }

  function toggleDevice(ip) {
    control(streamFor(ip) ? ["disconnect", ip] : ["connect", ip])
  }

  // Asks for a video with the desktop file chooser, then plays it on the
  // receiver at `ip`. The popup closes first so the chooser is not covered.
  function chooseVideoFor(ip) {
    if (browseProc.running || !addressPattern.test(ip)) return
    playTarget = ip
    close()
    browseProc.command = ["omarchy-file-select", "--title", strings.t("play.pick"), "--extensions", Playback.videoExtensions]
    browseProc.running = true
  }

  // Plays `path` on the receiver at `ip`. Mirroring or playback already
  // running on that receiver is stopped first; both values reach the shell as
  // positional parameters, never as part of the command text.
  function playFile(ip, path) {
    var source = Playback.normalizeSource(path, homeDir)
    if (source === "" || !addressPattern.test(ip)) return
    playError = ""
    playProc.command = ["sh", "-c", "doubletake ctl disconnect \"$1\" >/dev/null 2>&1; exec doubletake ctl play \"$2\" \"$1\"",
      "sh", ip, source]
    playProc.running = false
    playProc.running = true
  }

  function applyPlayResult(text) {
    var resp = parse(text)
    if (resp && resp.ok === false) playError = strings.t("play.failed").arg(clean(resp.error))
  }

  // Saves the new settings. A change to the daemon's flags restarts it (after a
  // graceful disconnect, so its audio output is removed rather than leaked);
  // a change of loopback source only rewrites the env file. The text comes from
  // Settings.envText, which only emits listed or validated values.
  function applySetting(key, value) {
    var next = Settings.copy(settings)
    next[key] = value
    var restart = Settings.build(next) !== Settings.build(settings)
    persist(next, restart)
    if (restart) beginApply()
  }

  function persist(next, restart) {
    settings = next
    expandedSetting = ""
    saveProc.command = ["sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\" && if [ \"$3\" = restart ]; then doubletake ctl disconnect >/dev/null 2>&1; systemctl --user restart doubletake.service; fi",
      "sh", envPath, Settings.envText(next), restart ? "restart" : "keep"]
    saveProc.running = false
    saveProc.running = true
  }

  function beginApply() {
    notice = ""
    restartIssued = false
    applying = true
    applyTimer.restart()
  }

  function finishApply() {
    applying = false
    applyTimer.stop()
  }

  // The daemon did not come back: fall back to the defaults, which are known to start.
  function abandonApply() {
    applying = false
    notice = strings.t("offline.reset")
    persist(Settings.copy(Settings.defaults), false)
  }

  // Short, readable name for a monitor source: "Music Virtual Input (Pulse).monitor"
  // becomes "Music Virtual Input"; a raw ALSA card name becomes "Speakers (analog-stereo)".
  function prettySource(name) {
    var base = name.replace(/\.monitor$/, "").replace(/ \(Pulse\)$/, "")
    var alsa = base.match(/^alsa_output\.[^.]+\.(.+)$/)
    return alsa ? "Speakers (" + alsa[1] + ")" : base
  }

  // Virtual sources, Pulsemeeter's or any other: the monitors of virtual inputs
  // and the virtual outputs, but no hardware device and not doubletake's own output.
  function applySources(text) {
    var out = []
    var lines = String(text).split("\n")
    for (var i = 0; i < lines.length && out.length < maxItems; i++) {
      var name = lines[i].split("\t")[1]
      if (name && Settings.isSourceName(name) && !/^(alsa_|bluez_|doubletake)/.test(name)) out.push(name)
    }
    virtualSources = out
  }

  // Runs loopback.sh for desiredSource. A request made while it runs is repeated
  // once it finishes, so the last request always wins.
  function syncLoopback() {
    if (loopbackProc.running) { loopbackRerun = true; return }
    loopbackProc.command = ["sh", loopbackScript, desiredSource]
    loopbackProc.running = true
  }

  onDesiredSourceChanged: syncLoopback()
  // The daemon (re)appeared: give it the saved look.
  onOnlineChanged: if (online) pushFx()

  property int volumePending: -1

  // Sets the volume of the daemon's doubletake audio output (percent, 0-100).
  // It has no effect when no doubletake output exists (not mirroring, or the
  // system default output is being copied). Calls arriving while one is running
  // collapse into the latest value.
  function applyVolume(percent) {
    var p = Math.max(0, Math.min(100, Math.round(percent)))
    if (volumeProc.running) { volumePending = p; return }
    volumeProc.command = ["sh", "-c",
      "sink=$(pactl list short modules | grep module-null-sink | grep -o 'sink_name=doubletake[A-Za-z0-9_]*' | tail -1 | cut -d= -f2); [ -n \"$sink\" ] && pactl set-sink-volume \"$sink\" \"$1%\"",
      "sh", String(p)]
    volumeProc.running = true
  }

  // Sends the saved look to the daemon: the full video_adjust argv, then the
  // full eq argv. Calls arriving while one is running collapse into the
  // latest value, exactly like applyVolume. Nothing is sent while offline.
  function sendFx(kind) {
    if (!online) return
    if (kind === "video") fxVideoDirty = true
    else if (kind === "eq") fxEqDirty = true
    pumpFx()
  }

  function pumpFx() {
    if (fxProc.running || !online) return
    var args = null
    if (fxVideoDirty) { fxVideoDirty = false; args = Fx.videoArgv(fx.video) }
    else if (fxEqDirty) { fxEqDirty = false; args = Fx.eqArgv(fx.eq) }
    else return
    fxProc.command = [root.ctl, "ctl"].concat(args)
    fxProc.running = true
  }

  // Pushes the whole saved look; used when the daemon (re)appears and at load.
  function pushFx() {
    if (!fxLoaded) return
    fxVideoDirty = true
    fxEqDirty = true
    pumpFx()
  }

  // Live update while a slider moves; the caller persists on release.
  function nudgeVideo(key, value) {
    var f = Fx.videoField(key)
    if (!f) return
    var next = Fx.copyFx(fx)
    next.video[key] = Fx.clampNum(value, f.min, f.max, next.video[key])
    fx = next
    sendFx("video")
  }

  function commitVideo(key, value) { nudgeVideo(key, value); persistFx() }

  function resetVideo(key) {
    var f = Fx.videoField(key)
    if (!f) return
    var next = Fx.copyFx(fx)
    next.video[key] = f.def
    fx = next
    sendFx("video")
    persistFx()
  }

  function nudgeEq(index, value) {
    if (index < 0 || index >= Fx.eqCount) return
    var next = Fx.copyFx(fx)
    next.eq[index] = Fx.clampNum(value, Fx.eqMin, Fx.eqMax, next.eq[index])
    fx = next
    sendFx("eq")
  }

  function commitEq(index, value) { nudgeEq(index, value); persistFx() }

  function resetEq() {
    var next = Fx.copyFx(fx)
    for (var i = 0; i < Fx.eqCount; i++) next.eq[i] = 0
    fx = next
    sendFx("eq")
    persistFx()
  }

  function applyEqPreset(name) {
    var p = Fx.presets[name]
    if (!p) return
    var next = Fx.copyFx(fx)
    next.eq = p.slice()
    fx = next
    sendFx("eq")
    persistFx()
  }

  // Writes fx.json with positional parameters, never interpolating values
  // into the command text, like persist() does for plugin.env.
  function persistFx() {
    fxLoaded = true
    fxSaveProc.command = ["sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"",
      "sh", fxPath, Fx.serializeFx(fx)]
    fxSaveProc.running = false
    fxSaveProc.running = true
  }

  // Toggles pause on the file playback, or seeks it. seekTo clamps into
  // [0, duration] when the duration is known; both are no-ops without one.
  function togglePause() {
    if (!mediaStream) return
    control([mediaStream.paused ? "resume" : "pause", mediaStream.ip])
  }

  function seekTo(ms) {
    if (!mediaStream) return
    var target = Math.max(0, Math.round(ms))
    if (mediaStream.durationMs > 0) target = Math.min(mediaStream.durationMs, target)
    control(["seek", String(target), mediaStream.ip])
  }

  function seekBy(deltaMs) {
    if (!mediaStream) return
    seekTo(mediaStream.positionMs + deltaMs)
  }

  function dismissPlayer() { playerHiddenFor = mediaKey }
  function reopenPlayer() { playerHiddenFor = "" }
  function togglePlayer() { if (playerVisible) dismissPlayer(); else reopenPlayer() }

  // Mirroring just started: its output exists now, so give it the saved volume.
  onStreamingChanged: if (streaming) volumeTimer.restart()

  function optionsFor(field) {
    if (field.key === "audio") return audioOptions()
    return field.options.map(function(value) {
      return { value: value, label: strings.t("opt." + field.key + "." + value) }
    })
  }

  // "System default output" plus each virtual input. The raw doubletake output
  // is only listed when an older saved setting still uses it.
  function audioOptions() {
    var opts = [{ value: "monitor", label: strings.t("opt.audio.monitor") }]
    if (settings.audio === "output") opts.push({ value: "output", label: strings.t("opt.audio.output") })
    var names = virtualSources.slice()
    if (Settings.isSourceName(settings.audio) && names.indexOf(settings.audio) < 0) names.push(settings.audio)
    names.forEach(function(n) { opts.push({ value: n, label: strings.t("opt.audio.mirror").arg(prettySource(n)) }) })
    return opts
  }

  onPopupOpenChanged: {
    if (popupOpen) { refresh(); scan(); refreshSources() }
  }

  // Loopbacks left by an earlier instance of this widget are removed at load.
  Component.onCompleted: { envFile.reload(); syncLoopback() }

  FileView {
    id: envFile
    path: root.envPath
    onLoaded: root.settings = Settings.parse(text())
  }

  // The saved look. Loaded at startup and pushed to the daemon whenever it
  // turns from offline to online, so the saved look survives daemon restarts.
  FileView {
    id: fxFile
    path: root.fxPath
    onLoaded: {
      root.fx = Fx.parseFx(text())
      root.fxLoaded = true
      if (root.online) root.pushFx()
    }
    // First run: no saved look yet, so the defaults stand.
    onLoadFailed: root.fxLoaded = true
  }

  Process {
    id: statusProc
    command: [root.ctl, "ctl", "status"]
    stdout: StdioCollector { onStreamFinished: root.applyStatus(text) }
    onExited: function(exitCode) {
      // doubletake ctl exits 1 with an error on stderr when the daemon is unreachable.
      if (exitCode !== 0 && !root.parse(statusProc.stdout.text)) root.applyStatus("")
    }
  }

  Process {
    id: scanProc
    command: [root.ctl, "ctl", "discover"]
    stdout: StdioCollector { onStreamFinished: root.applyDevices(text) }
    onExited: root.scanning = false
  }

  Process {
    id: devicesProc
    command: [root.ctl, "ctl", "devices"]
    stdout: StdioCollector { onStreamFinished: root.applyDevices(text) }
  }

  Process {
    id: actionProc
    onExited: root.refresh()
  }

  Process {
    id: browseProc
    stdout: StdioCollector {
      onStreamFinished: root.playFile(root.playTarget, String(text).split("\n")[0])
    }
  }

  Process {
    id: playProc
    stdout: StdioCollector { onStreamFinished: root.applyPlayResult(text) }
    onExited: root.refresh()
  }

  Process {
    id: saveProc
    onExited: {
      if (root.applying) root.restartIssued = true
      root.refresh()
      if (root.popupOpen) root.scan()
    }
  }

  Process {
    id: sourcesProc
    command: ["pactl", "list", "short", "sources"]
    stdout: StdioCollector { onStreamFinished: root.applySources(text) }
  }

  Process {
    id: loopbackProc
    onExited: function(exitCode) {
      if (exitCode !== 0) console.warn("wils.doubletake: loopback.sh failed with status " + exitCode)
      if (root.loopbackRerun) {
        root.loopbackRerun = false
        root.syncLoopback()
      }
    }
  }

  Process {
    id: volumeProc
    onExited: {
      if (root.volumePending >= 0) {
        var p = root.volumePending
        root.volumePending = -1
        root.applyVolume(p)
      }
    }
  }

  // One video-adjust or eq send at a time; a send queued while one runs goes
  // out next with the latest values (see pumpFx).
  Process {
    id: fxProc
    onExited: root.pumpFx()
  }

  Process {
    id: fxSaveProc
  }

  Timer {
    id: volumeTimer
    interval: 800
    onTriggered: root.applyVolume(Number(root.settings.volume))
  }

  Timer {
    id: applyTimer
    interval: root.applyTimeoutMs
    onTriggered: if (root.applying) root.abandonApply()
  }

  Process { id: startProc; command: ["systemctl", "--user", "start", "doubletake.service"]; onExited: root.refresh() }

  // Polled slowly while idle and faster while the popup is open or a PIN is pending.
  Timer {
    interval: root.applying ? 1000 : root.popupOpen || root.pinStream ? 2000 : 8000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.refresh()
      if (root.popupOpen) { root.refreshSources(); root.pollDevices() }
    }
  }

  // While the floating player is up, poll fast enough for the scrub bar to
  // track playback. The knob holds still while dragged (see PlayerWindow).
  Timer {
    interval: 500
    running: root.playerVisible
    repeat: true
    onTriggered: root.refresh()
  }

  // Floating transport window for file playback. Separate from the popup
  // panel; shown while a media stream exists unless closed for it.
  PlayerWindow {
    id: player
    host: root
    anchorItem: root
    strings: strings
    open: root.playerVisible
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: !root.online ? "\uDB81\uDF8A" : root.streaming ? "\uDB80\uDD19" : "\uDB80\uDD18"
    active: root.streaming || root.pinStream !== null
    tooltipText: !root.online ? strings.t("tooltip.offline")
      : root.streaming ? strings.t("tooltip.streaming").arg(root.streamingStreams.map(function(s) { return s.name }).join(", "))
      : strings.t("tooltip.idle")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.online && root.streams.length > 0) root.control(["disconnect"])
      } else if (root.popupOpen) {
        root.close()
      } else {
        root.popupOpen = true
      }
    }
  }

  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.spacing.md

      // Header: title and one-line status.
      Column {
        width: parent.width
        spacing: Style.spacing.xxs

        Text {
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Text {
          width: parent.width
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: root.subtitle
          color: root.streaming ? Commons.Color.accent : Commons.Color.popups.text
          opacity: root.streaming ? 1 : 0.65
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      PanelSeparator { foreground: Commons.Color.popups.text }

      // Daemon down: explain and offer to start it.
      Column {
        visible: !root.online && !root.applying
        width: parent.width
        spacing: Style.spacing.md

        Text {
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.notice !== "" ? root.notice : strings.t("offline")
          color: Commons.Color.popups.text
          opacity: 0.75
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Button {
          iconText: "\uDB81\uDC0A"
          text: strings.t("offline.start")
          foreground: Commons.Color.popups.text
          bordered: true
          onClicked: startProc.running = true
        }
      }

      // Daemon restarting after a setting change: indeterminate progress bar.
      Column {
        visible: root.applying
        width: parent.width
        spacing: Style.spacing.md

        Text {
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: strings.t("applying")
          color: Commons.Color.popups.text
          opacity: 0.75
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          id: track
          width: parent.width
          height: Style.space(4)
          radius: height / 2
          clip: true
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.15)

          Rectangle {
            id: segment
            width: track.width * 0.35
            height: parent.height
            radius: height / 2
            color: Commons.Color.accent

            // Constant motion, so linear; runs only while the bar is visible.
            SequentialAnimation on x {
              running: root.applying
              loops: Animation.Infinite
              NumberAnimation { from: -segment.width; to: track.width; duration: Style.duration(1100); easing.type: Easing.Linear }
            }
          }
        }
      }

      // Receivers.
      Column {
        visible: root.ready
        width: parent.width
        spacing: Style.spacing.xxs

        PanelSectionHeader {
          text: strings.t("receivers")
          foreground: Commons.Color.popups.text
        }

        Text {
          visible: root.devices.length === 0
          width: parent.width
          topPadding: Style.spacing.xs
          bottomPadding: Style.spacing.xs
          leftPadding: Style.spacing.controlPaddingX
          textFormat: Text.PlainText
          text: root.scanning ? strings.t("scanning") : strings.t("none")
          color: Commons.Color.popups.text
          opacity: 0.6
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Repeater {
          model: root.devices
          delegate: ReceiverRow {
            required property var modelData
            name: modelData.name
            model: modelData.model
            status: root.statusFor(modelData.ip)
            statusText: status === "" ? "" : strings.t("status." + status)
            onTriggered: root.toggleDevice(modelData.ip)
            onFileRequested: root.chooseVideoFor(modelData.ip)
          }
        }

        Text {
          visible: root.playError !== ""
          width: parent.width
          topPadding: Style.spacing.xs
          leftPadding: Style.spacing.controlPaddingX
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.playError
          color: Commons.Color.popups.text
          opacity: 0.75
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        // PIN or password entry for the receiver that is waiting for one.
        Column {
          visible: root.pinStream !== null
          width: parent.width
          spacing: Style.spacing.md
          topPadding: Style.spacing.md

          Row {
            width: parent.width
            spacing: Style.spacing.md

            TextField {
              id: pinField
              width: parent.width - submitButton.width - parent.spacing
              maximumLength: 64
              password: root.pinStream !== null && root.pinStream.credential === "password"
              foreground: Commons.Color.popups.text
              placeholderText: root.pinStream === null ? ""
                : strings.t("pin.placeholder." + root.pinStream.credential).arg(root.pinStream.name)
              onAccepted: { root.submitPin(text); text = "" }
              onVisibleChanged: if (visible) forceActiveFocus()
            }

            Button {
              id: submitButton
              text: strings.t("pin.submit")
              foreground: Commons.Color.popups.text
              bordered: true
              enabled: pinField.text !== ""
              onClicked: { root.submitPin(pinField.text); pinField.text = "" }
            }
          }
        }
      }

      PanelSeparator { visible: root.ready && !root.fxOpen; foreground: Commons.Color.popups.text }

      // Stream settings (shared with the floating player).
      StreamSettings {
        visible: root.ready && !root.fxOpen
        settings: root.settings
        audioOptions: root.audioOptions()
        expandedKey: root.expandedSetting
        bar: root.bar
        strings: strings
        onPicked: function(k, v) { root.applySetting(k, v) }
        onToggled: function(k) { root.expandedSetting = root.expandedSetting === k ? "" : k }
        onVolumeMoved: function(v) { root.applyVolume(v) }
        onVolumeReleased: function(v) { root.applySetting("volume", String(Math.round(v))) }
      }

      PanelSeparator { visible: root.ready && root.fxOpen; foreground: Commons.Color.popups.text }

      // Video & Audio section (shared with the floating player).
      FxSettings {
        visible: root.ready && root.fxOpen
        fx: root.fx
        bar: root.bar
        strings: strings
        onVideoMoved: function(k, v) { root.nudgeVideo(k, v) }
        onVideoReleased: function(k, v) { root.commitVideo(k, v) }
        onVideoReset: function(k) { root.resetVideo(k) }
        onEqMoved: function(i, v) { root.nudgeEq(i, v) }
        onEqReleased: function(i, v) { root.commitEq(i, v) }
        onEqReset: root.resetEq()
        onEqPreset: function(n) { root.applyEqPreset(n) }
      }

      PanelSeparator { visible: root.ready; foreground: Commons.Color.popups.text }

      // Actions: what is playing on the left (player, mute, stop), tools on
      // the right (rescan, settings). Icons only; tooltips name them.
      Item {
        visible: root.ready
        width: parent.width
        height: Math.max(playbackActions.implicitHeight, toolActions.implicitHeight)

        Row {
          id: playbackActions
          anchors.left: parent.left
          spacing: Style.spacing.md

          Button {
            visible: root.mediaStream !== null
            iconText: "\uDB81\uDC0A"
            tooltipText: strings.t("action.player")
            foreground: Commons.Color.popups.text
            selected: root.playerVisible
            onClicked: root.togglePlayer()
          }
          Button {
            visible: root.streams.length > 0
            iconText: root.allMuted ? "\uDB81\uDD81" : "\uDB81\uDD7E"
            tooltipText: root.allMuted ? strings.t("action.unmute") : strings.t("action.mute")
            foreground: Commons.Color.popups.text
            onClicked: root.control([root.allMuted ? "unmute" : "mute"])
          }
          Button {
            visible: root.streams.length > 0
            iconText: "\uDB81\uDCDB"
            tooltipText: strings.t("action.stop")
            foreground: Commons.Color.popups.text
            onClicked: root.control(["disconnect"])
          }
        }

        Row {
          id: toolActions
          anchors.right: parent.right
          spacing: Style.spacing.md

          Button {
            iconText: "\uDB81\uDC50"
            tooltipText: strings.t("action.rescan")
            foreground: Commons.Color.popups.text
            onClicked: root.scan()
          }
          Button {
            iconText: "\uDB81\uDC93"
            tooltipText: strings.t("action.settings")
            foreground: Commons.Color.popups.text
            selected: root.fxOpen
            onClicked: root.fxOpen = !root.fxOpen
          }
        }
      }
    }
  }
}
