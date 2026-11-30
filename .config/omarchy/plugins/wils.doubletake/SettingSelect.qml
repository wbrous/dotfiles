import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One stream setting: a row showing its label and current value that expands
// in place into its choices. Expanding in place keeps the choices inside the
// card, which a floating dropdown would clip.
// Contract: `options` is [{ value, label }]; `picked(value)` fires only for a
// value different from `value`.
Item {
  id: root

  property string label: ""
  property string value: ""
  property var options: []
  property bool expanded: false

  signal picked(string value)
  signal toggled()

  readonly property string currentLabel: {
    for (var i = 0; i < options.length; i++) if (options[i].value === value) return options[i].label
    return value
  }

  width: parent ? parent.width : 0
  implicitHeight: header.height + choices.height

  Rectangle {
    id: header
    width: parent.width
    height: Style.spacing.popupRowHeight
    radius: Style.cornerRadius
    color: headerMouse.containsMouse || root.expanded ? Style.hoverFill : "transparent"

    Text {
      id: labelText
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.label
      color: Commons.Color.popups.text
      opacity: 0.75
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Text {
      id: chevron
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.controlPaddingX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.expanded ? "\uDB80\uDD43" : "\uDB80\uDD40"
      color: Commons.Color.popups.text
      opacity: 0.6
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Text {
      anchors.right: chevron.left
      anchors.rightMargin: Style.spacing.md
      anchors.left: labelText.right
      anchors.leftMargin: Style.spacing.lg
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: root.currentLabel
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    MouseArea {
      id: headerMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggled()
    }
  }

  Column {
    id: choices
    anchors.top: header.bottom
    width: parent.width
    height: root.expanded ? implicitHeight : 0
    visible: root.expanded
    topPadding: Style.spacing.xs
    bottomPadding: Style.spacing.xs

    Repeater {
      model: root.options
      delegate: PopupMenuRow {
        required property var modelData
        width: choices.width
        text: modelData.label
        checked: modelData.value === root.value
        onTriggered: {
          if (modelData.value !== root.value) root.picked(modelData.value)
          root.toggled()
        }
      }
    }
  }
}
