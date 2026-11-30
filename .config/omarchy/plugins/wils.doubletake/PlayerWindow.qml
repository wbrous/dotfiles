import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Fx.js" as Fx
import "Playback.js" as Playback

// Floating player for file playback on a receiver.
//
// A transparent full-screen overlay window whose input mask is only the card,
// so everything around the card stays click-through and the card itself moves
// in QML (smooth dragging, no layer-shell margin round trips). The card is
// sized explicitly from its content; its bottom edge is the fixed anchor, so
// opening the settings drawer grows it upward.
//
// Contract
// - `host` is the BarWidget root: `mediaStream` ({ name, mediaSource,
//   positionMs, durationMs, paused, ... } or null), the transport methods
//   (`togglePause`, `seekTo`, `seekBy`, `dismissPlayer`) and the settings
//   methods the two settings sections call.
// - `anchorItem` is any item in the bar window; it picks the output.
// - `open` shows or hides the player. Hiding never loses the drag position.
PanelWindow {
  id: root

  property var host: null
  property Item anchorItem: null
  property var strings: null
  property bool open: false
  // "", "stream" or "fx": which settings section the drawer shows.
  property string panel: ""

  // Card placement: left edge and distance from the screen bottom. Until the
  // card has been dragged it sits bottom-centre.
  property bool placed: false
  property real placedX: 0
  property real placedBottom: 0

  readonly property var stream: host ? host.mediaStream : null
  readonly property string fileName: stream ? Playback.displayName(stream.mediaSource) : ""
  readonly property bool paused: stream !== null && stream.paused
  readonly property real edgeGap: Style.space(8)
  readonly property real homeBottom: (host && host.bar && host.bar.position === "bottom" ? host.bar.barSize : 0) + Style.space(32)
  readonly property real drawerMaxHeight: Math.min(Style.space(440), root.height * 0.55)

  screen: anchorItem && anchorItem.QsWindow.window ? anchorItem.QsWindow.window.screen : null
  visible: open || card.opacity > 0
  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "wils-doubletake-player"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  mask: Region { item: root.open ? card : null }

  Binding { target: root.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: root.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

  // Keeps the whole card on screen, whatever moved or resized it.
  function place(x, bottom) {
    placedX = Math.max(edgeGap, Math.min(root.width - card.width - edgeGap, x))
    placedBottom = Math.max(edgeGap, Math.min(root.height - card.height - edgeGap, bottom))
    placed = true
  }

  function toggle(name) { panel = panel === name ? "" : name }

  onWidthChanged: if (placed) place(placedX, placedBottom)
  onHeightChanged: if (placed) place(placedX, placedBottom)

  BorderSurface {
    id: card

    readonly property real shown: root.open ? 1 : 0

    width: Math.min(Style.space(460), root.width - root.edgeGap * 2)
    height: body.implicitHeight + contentTopInset + contentBottomInset
    x: root.placed ? root.placedX : Math.round((root.width - width) / 2)
    y: root.height - (root.placed ? root.placedBottom : root.homeBottom) - height
    onHeightChanged: if (root.placed) root.place(root.placedX, root.placedBottom)

    color: Commons.Color.popups.background
    borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Math.max(1, Style.space(2)))
    padding: Style.spacing.popupPadding
    radius: Style.cornerRadius

    // Rises out of the bottom edge as it fades in, like the bar popups.
    opacity: openProgress
    scale: 0.97 + 0.03 * openProgress
    transformOrigin: Item.Bottom
    property real openProgress: shown
    Behavior on openProgress {
      id: opening
      NumberAnimation {
        duration: Style.duration(opening.targetValue > 0 ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    Column {
      id: body
      x: card.contentLeftInset
      y: card.contentTopInset
      width: card.width - card.contentLeftInset - card.contentRightInset
      spacing: Style.spacing.md

      // ---- Title bar: drag handle, file name, settings toggles, close. ----
      Item {
        id: header
        width: parent.width
        height: Style.space(44)

        // Declared first so the buttons above it take their own clicks.
        MouseArea {
          id: drag
          anchors.fill: parent
          cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
          property real startX: 0
          property real startY: 0
          property real startLeft: 0
          property real startBottom: 0
          onPressed: function(mouse) {
            var p = mapToItem(null, mouse.x, mouse.y)
            startX = p.x
            startY = p.y
            startLeft = card.x
            startBottom = root.height - card.y - card.height
          }
          onPositionChanged: function(mouse) {
            if (!pressed) return
            var p = mapToItem(null, mouse.x, mouse.y)
            root.place(startLeft + p.x - startX, startBottom - (p.y - startY))
          }
        }

        Column {
          anchors.left: parent.left
          anchors.leftMargin: Style.spacing.controlPaddingX
          anchors.right: actions.left
          anchors.rightMargin: Style.spacing.md
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xxs

          Text {
            width: parent.width
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            text: root.fileName
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          Text {
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: !root.stream ? "" : root.paused ? root.strings.t("player.paused").arg(root.stream.name) : root.stream.name
            color: Commons.Color.popups.text
            opacity: 0.6
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          id: actions
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xs

          Button {
            iconText: "\uDB80\uDD18"
            tooltipText: root.strings.t("stream")
            foreground: Commons.Color.popups.text
            selected: root.panel === "stream"
            onClicked: root.toggle("stream")
          }
          Button {
            iconText: "\uDB81\uDE2E"
            tooltipText: root.strings.t("fx.title")
            foreground: Commons.Color.popups.text
            selected: root.panel === "fx"
            onClicked: root.toggle("fx")
          }
          Button {
            iconText: "\uDB80\uDD56"
            tooltipText: root.strings.t("player.close")
            foreground: Commons.Color.popups.text
            onClicked: host.dismissPlayer()
          }
        }
      }

      // ---- Scrub bar with elapsed and total time. ----
      Item {
        width: parent.width
        height: Style.space(30)

        Text {
          id: elapsed
          anchors.left: parent.left
          anchors.leftMargin: Style.spacing.controlPaddingX
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(50)
          textFormat: Text.PlainText
          text: Fx.formatTime(scrubber.shownMs)
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Scrubber {
          id: scrubber
          anchors.left: elapsed.right
          anchors.right: total.left
          anchors.rightMargin: Style.spacing.md
          anchors.verticalCenter: parent.verticalCenter
          positionMs: root.stream ? root.stream.positionMs : 0
          durationMs: root.stream ? root.stream.durationMs : 0
          paused: root.paused
          onSeekRequested: function(ms) { host.seekTo(ms) }
        }

        Text {
          id: total
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.controlPaddingX
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(50)
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: scrubber.seekable ? Fx.formatTime(scrubber.durationMs) : "--:--"
          color: Commons.Color.popups.text
          opacity: 0.7
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      // ---- Transport: back 10 s, play/pause, forward 10 s. ----
      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(22)

        Button {
          anchors.verticalCenter: parent.verticalCenter
          iconText: "\uDB83\uDD2A"
          iconSize: Style.space(22)
          tooltipText: root.strings.t("player.back")
          foreground: Commons.Color.popups.text
          enabled: scrubber.seekable
          onClicked: host.seekBy(-10000)
        }

        Item {
          id: playButton
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(48)
          height: width

          Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Commons.Color.accent
            opacity: playArea.containsMouse ? 1 : 0.9
            scale: playArea.pressed ? 0.94 : playArea.containsMouse ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: Style.duration(90) } }
            Behavior on opacity { NumberAnimation { duration: Style.duration(90) } }
          }

          OpticalGlyph {
            anchors.centerIn: parent
            width: Style.space(26)
            height: width
            paintedSize: Style.space(22)
            fontSize: Style.space(24)
            text: root.paused ? "\uDB81\uDC0A" : "\uDB80\uDFE4"
            color: Commons.Color.popups.background
          }

          MouseArea {
            id: playArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: host.togglePause()
          }

          PanelToolTip {
            visible: playArea.containsMouse
            text: root.paused ? root.strings.t("player.play") : root.strings.t("player.pause")
          }
        }

        Button {
          anchors.verticalCenter: parent.verticalCenter
          iconText: "\uDB83\uDD71"
          iconSize: Style.space(22)
          tooltipText: root.strings.t("player.forward")
          foreground: Commons.Color.popups.text
          enabled: scrubber.seekable
          onClicked: host.seekBy(10000)
        }
      }

      // ---- Settings drawer: the stream settings or Video & Audio. ----
      Item {
        id: drawer
        width: parent.width
        height: root.panel === "" ? 0 : Math.min(scroller.contentHeight, root.drawerMaxHeight) + separator.height + Style.spacing.md
        clip: true
        visible: height > 0
        Behavior on height {
          NumberAnimation {
            duration: Style.duration(160)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }

        PanelSeparator {
          id: separator
          foreground: Commons.Color.popups.text
        }

        Flickable {
          id: scroller
          anchors.top: separator.bottom
          anchors.topMargin: Style.spacing.md
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          contentWidth: width
          contentHeight: sections.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          clip: true

          Column {
            id: sections
            width: scroller.width

            StreamSettings {
              visible: root.panel === "stream"
              width: parent.width
              settings: host ? host.settings : {}
              audioOptions: host ? host.audioOptions() : []
              expandedKey: host ? host.expandedSetting : ""
              bar: host ? host.bar : null
              strings: root.strings
              onPicked: function(k, v) { host.applySetting(k, v) }
              onToggled: function(k) { host.expandedSetting = host.expandedSetting === k ? "" : k }
              onVolumeMoved: function(v) { host.applyVolume(v) }
              onVolumeReleased: function(v) { host.applySetting("volume", String(Math.round(v))) }
            }

            FxSettings {
              visible: root.panel === "fx"
              width: parent.width
              fx: host ? host.fx : Fx.copyFx(Fx.defaults)
              bar: host ? host.bar : null
              strings: root.strings
              onVideoMoved: function(k, v) { host.nudgeVideo(k, v) }
              onVideoReleased: function(k, v) { host.commitVideo(k, v) }
              onVideoReset: function(k) { host.resetVideo(k) }
              onEqMoved: function(i, v) { host.nudgeEq(i, v) }
              onEqReleased: function(i, v) { host.commitEq(i, v) }
              onEqReset: host.resetEq()
              onEqPreset: function(n) { host.applyEqPreset(n) }
            }
          }
        }
      }
    }
  }
}
