import QtQuick
import qs.Commons
import qs.Commons as Commons

// One discovered receiver: its name, its model, and what mirroring is doing.
// Contract: `status` is "", "connecting", "pin_required" or "streaming";
// `triggered()` fires on a click on the row; `fileRequested()` fires on a click
// on the file button, which appears on the right while the row is hovered.
// All text is shown as plain text.
Rectangle {
  id: root

  property string name: ""
  property string model: ""
  property string status: ""
  property string statusText: ""
  signal triggered()
  signal fileRequested()

  readonly property bool streaming: status === "streaming"
  readonly property bool hot: rowHover.hovered

  width: parent ? parent.width : 0
  height: Math.max(Style.spacing.popupRowHeight, textColumn.implicitHeight + Style.spacing.md * 2)
  radius: Style.cornerRadius
  color: hot ? Style.hoverFill : streaming ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12) : "transparent"

  HoverHandler { id: rowHover }

  Rectangle {
    id: dot
    anchors.left: parent.left
    anchors.leftMargin: Style.spacing.controlPaddingX
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(8)
    height: width
    radius: width / 2
    color: root.streaming ? Commons.Color.accent : "transparent"
    border.width: root.streaming ? 0 : 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.4)
  }

  Column {
    id: textColumn
    anchors.left: dot.right
    anchors.leftMargin: Style.spacing.lg
    anchors.right: statusLabel.left
    anchors.rightMargin: Style.spacing.md
    anchors.verticalCenter: parent.verticalCenter

    Text {
      width: parent.width
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: root.name
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: root.streaming
    }
    Text {
      visible: root.model !== ""
      width: parent.width
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: root.model
      color: Commons.Color.popups.text
      opacity: 0.55
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Text {
    id: statusLabel
    anchors.right: parent.right
    // Makes room for the file button while it is shown.
    anchors.rightMargin: root.hot ? fileButton.width + Style.spacing.md * 2 : Style.spacing.controlPaddingX
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.statusText
    color: root.streaming ? Commons.Color.accent : Commons.Color.popups.text
    opacity: root.streaming ? 1 : 0.7
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.triggered()
  }

  // Plays a video file on this receiver. Declared after rowMouse so it takes
  // its own clicks.
  Rectangle {
    id: fileButton
    visible: root.hot
    anchors.right: parent.right
    anchors.rightMargin: Style.spacing.md
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(26)
    height: width
    radius: Style.cornerRadius
    color: fileMouse.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18) : "transparent"
    border.width: 1
    border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.35)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\uDB80\uDE14"
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    MouseArea {
      id: fileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.fileRequested()
    }
  }
}
