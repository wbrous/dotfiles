import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Settings.js" as Settings

// The STREAM settings section, shared by the popup and the floating player
// so behaviour is identical in both. `Settings.js` stays the single source
// of valid values; this file is only layout.
// Contract: `settings` is a Settings.js-shaped object; `audioOptions` is the
// [{ value, label }] list for the audio field; `expandedKey` names the open
// row ("" for none). `picked(key, value)` fires for an applied setting,
// `toggled(key)` opens/closes a row, `volumeMoved(v)` fires while the volume
// slider moves and `volumeReleased(v)` on release.
Column {
  id: root

  property var settings: ({})
  property var audioOptions: []
  property string expandedKey: ""
  property QtObject bar: null
  property var strings: null

  signal picked(string key, string value)
  signal toggled(string key)
  signal volumeMoved(real value)
  signal volumeReleased(real value)

  function optionsFor(field) {
    if (field.key === "audio") return audioOptions
    var out = []
    for (var i = 0; i < field.options.length; i++) {
      out.push({ value: field.options[i], label: strings.t("opt." + field.key + "." + field.options[i]) })
    }
    return out
  }

  width: parent ? parent.width : 0
  spacing: Style.spacing.xxs

  PanelSectionHeader {
    text: strings.t("stream")
    foreground: Commons.Color.popups.text
  }

  Repeater {
    model: Settings.fields
    delegate: SettingSelect {
      required property var modelData
      label: strings.t("setting." + modelData.key)
      // A setting not loaded yet reads as empty rather than undefined.
      value: root.settings && root.settings[modelData.key] !== undefined ? String(root.settings[modelData.key]) : ""
      options: root.optionsFor(modelData)
      expanded: root.expandedKey === modelData.key
      onToggled: root.toggled(modelData.key)
      onPicked: function(v) { root.picked(modelData.key, v) }
    }
  }

  // Volume of the doubletake output, which is what the receiver plays.
  Item {
    id: volumeRow
    width: parent.width
    height: Style.spacing.popupRowHeight
    enabled: root.settings.audio !== "monitor"
    opacity: enabled ? 1 : 0.4

    Text {
      id: volumeLabel
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: strings.t("setting.volume")
      color: Commons.Color.popups.text
      opacity: 0.75
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Text {
      id: volumeValue
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.controlPaddingX
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(36)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: Commons.I18n.formatNumber(volumeSlider.liveValue, 0) + "%"
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    PanelSlider {
      id: volumeSlider
      bar: root.bar
      anchors.left: volumeLabel.right
      anchors.leftMargin: Style.spacing.md
      anchors.right: volumeValue.left
      anchors.rightMargin: Style.spacing.xs
      anchors.verticalCenter: parent.verticalCenter
      minimum: 0
      maximum: 100
      step: 1
      integer: true
      fillColor: Commons.Color.accent
      knobColor: Commons.Color.popups.text
      value: Number(root.settings.volume)
      onMoved: function(v) { root.volumeMoved(v) }
      onReleased: function(v) { root.volumeReleased(v) }
    }
  }

  Text {
    width: parent.width
    topPadding: Style.spacing.xs
    leftPadding: Style.spacing.controlPaddingX
    rightPadding: Style.spacing.controlPaddingX
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: strings.t("stream.hint")
    color: Commons.Color.popups.text
    opacity: 0.5
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
