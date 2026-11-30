import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Fx.js" as Fx

// Scrub bar for file playback.
//
// Contract
// - `positionMs` / `durationMs` come from the daemon, about twice a second;
//   between updates the bar advances on its own unless `paused`, so it moves
//   smoothly. `durationMs <= 0` means the length is unknown: the bar is shown
//   dimmed and takes no input.
// - Press or drag anywhere on the bar to seek. `seekRequested(ms)` fires when
//   the pointer goes down, at most every 250 ms during a drag, and once more
//   on release. The mouse wheel seeks by 5 s per notch.
// - While the pointer is down the bar follows it, ignoring daemon updates.
//   After release it stays on the requested position until the daemon reports
//   it (or 1.5 s pass), so the knob never snaps back to the old position.
// - A bubble with the time under the pointer shows while hovering or dragging.
Item {
  id: root

  property real positionMs: 0
  property real durationMs: 0
  property bool paused: false
  property color fill: Commons.Color.accent
  property color foreground: Commons.Color.popups.text

  signal seekRequested(real ms)

  readonly property bool seekable: durationMs > 0
  readonly property bool engaged: area.containsMouse || area.pressed
  readonly property real trackHeight: Style.space(engaged && seekable ? 6 : 4)
  readonly property real shownMs: {
    if (!seekable) return 0
    if (area.pressed) return dragMs
    if (pendingMs >= 0 && nowMs < pendingUntil) return pendingMs
    var estimate = paused ? anchorMs : anchorMs + (nowMs - anchorAt)
    return Math.max(0, Math.min(durationMs, estimate))
  }
  readonly property real progress: seekable ? Math.max(0, Math.min(1, shownMs / durationMs)) : 0

  // Local interpolation between daemon updates.
  property real anchorMs: 0
  property double anchorAt: Date.now()
  property double nowMs: Date.now()
  // The position last requested, kept on screen until the daemon catches up.
  property real pendingMs: -1
  property double pendingUntil: 0
  property real dragMs: 0
  property real hoverMs: 0
  property double lastSent: 0

  implicitHeight: Style.space(28)
  opacity: seekable ? 1 : 0.4

  onPositionMsChanged: {
    anchorMs = positionMs
    anchorAt = Date.now()
    nowMs = anchorAt
    if (pendingMs >= 0 && Math.abs(positionMs - pendingMs) < 2000) pendingMs = -1
  }

  onPausedChanged: {
    // Freeze where the bar is now; resuming continues from there.
    anchorMs = shownMs
    anchorAt = Date.now()
    nowMs = anchorAt
  }

  Timer {
    interval: 100
    repeat: true
    running: root.visible && root.seekable
    onTriggered: root.nowMs = Date.now()
  }

  function msAt(x) {
    return Math.max(0, Math.min(1, (x - track.x) / Math.max(1, track.width))) * root.durationMs
  }

  function request(ms) {
    root.lastSent = Date.now()
    root.seekRequested(Math.round(ms))
  }

  Rectangle {
    id: track
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    height: root.trackHeight
    radius: height / 2
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.18)
    Behavior on height { NumberAnimation { duration: Style.duration(90) } }

    Rectangle {
      width: Math.round(parent.width * root.progress)
      height: parent.height
      radius: parent.radius
      color: root.fill
    }

    Rectangle {
      id: knob
      readonly property real size: Style.space(14)
      width: size
      height: size
      radius: size / 2
      x: Math.round(parent.width * root.progress - size / 2)
      anchors.verticalCenter: parent.verticalCenter
      color: root.foreground
      opacity: root.engaged && root.seekable ? 1 : 0
      scale: area.pressed ? 1.15 : 1
      Behavior on opacity { NumberAnimation { duration: Style.duration(90) } }
      Behavior on scale { NumberAnimation { duration: Style.duration(90) } }
    }
  }

  // The time under the pointer.
  Rectangle {
    id: bubble
    visible: root.engaged && root.seekable
    z: 10
    readonly property real wanted: area.pressed ? root.dragMs : root.hoverMs
    width: bubbleText.implicitWidth + Style.spacing.controlPaddingX * 2
    height: bubbleText.implicitHeight + Style.spacing.controlPaddingY * 2
    x: Math.max(0, Math.min(root.width - width, track.x + track.width * (wanted / Math.max(1, root.durationMs)) - width / 2))
    y: -height - Style.spacing.md
    radius: Style.cornerRadius
    color: Commons.Color.tooltip.background
    border.width: 1
    border.color: Commons.Color.tooltip.border

    Text {
      id: bubbleText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: Fx.formatTime(bubble.wanted)
      color: Commons.Color.tooltip.text
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    enabled: root.seekable
    hoverEnabled: true
    preventStealing: true
    cursorShape: Qt.PointingHandCursor

    onPressed: function(mouse) {
      root.dragMs = root.msAt(mouse.x)
      root.hoverMs = root.dragMs
      root.request(root.dragMs)
    }
    onPositionChanged: function(mouse) {
      root.hoverMs = root.msAt(mouse.x)
      if (!pressed) return
      root.dragMs = root.hoverMs
      if (Date.now() - root.lastSent >= 250) root.request(root.dragMs)
    }
    onReleased: {
      root.request(root.dragMs)
      root.pendingMs = root.dragMs
      root.pendingUntil = Date.now() + 1500
      root.anchorMs = root.dragMs
      root.anchorAt = Date.now()
    }
    onWheel: function(wheel) {
      var base = root.shownMs
      var target = Math.max(0, Math.min(root.durationMs, base + (wheel.angleDelta.y > 0 ? 5000 : -5000)))
      root.pendingMs = target
      root.pendingUntil = Date.now() + 1500
      root.request(target)
    }
  }
}
