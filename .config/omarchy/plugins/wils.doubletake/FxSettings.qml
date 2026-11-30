import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Fx.js" as Fx

// The Video & Audio section, shared by the popup and the floating player so
// behaviour is identical in both. `Fx.js` stays the single source of valid
// values; this file is only layout.
// Contract: `fx` is { video: {...}, eq: [10 numbers] }. `videoMoved(key, v)`
// fires while a video slider moves, `videoReleased(key, v)` on release (the
// owner persists there); `videoReset(key)` restores one field's default.
// `eqMoved(i, v)` / `eqReleased(i, v)` are the same for one EQ band;
// `eqReset()` zeroes all bands, `eqPreset(name)` applies a named preset.
Column {
  id: root

  property var fx: Fx.copyFx(Fx.defaults)
  property QtObject bar: null
  property var strings: null

  signal videoMoved(string key, real value)
  signal videoReleased(string key, real value)
  signal videoReset(string key)
  signal eqMoved(int index, real value)
  signal eqReleased(int index, real value)
  signal eqReset()
  signal eqPreset(string name)

  width: parent ? parent.width : 0
  spacing: Style.spacing.xxs

  PanelSectionHeader {
    text: strings.t("fx.title")
    foreground: Commons.Color.popups.text
  }

  Repeater {
    model: Fx.videoFields
    delegate: Item {
      required property var modelData
      readonly property string fieldKey: modelData.key
      width: root.width
      height: Style.spacing.popupRowHeight

      Text {
        id: fxLabel
        anchors.left: parent.left
        anchors.leftMargin: Style.spacing.controlPaddingX
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(76)
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: strings.t("fx." + fieldKey)
        color: Commons.Color.popups.text
        opacity: 0.75
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      PanelSlider {
        id: fxSlider
        bar: root.bar
        anchors.left: fxLabel.right
        anchors.leftMargin: Style.spacing.md
        anchors.right: fxValue.left
        anchors.rightMargin: Style.spacing.xs
        anchors.verticalCenter: parent.verticalCenter
        minimum: modelData.min
        maximum: modelData.max
        step: modelData.step
        fillColor: Commons.Color.accent
        knobColor: Commons.Color.popups.text
        value: Number(root.fx.video[fieldKey])
        onMoved: function(v) { root.videoMoved(fieldKey, v) }
        onReleased: function(v) { root.videoReleased(fieldKey, v) }
      }

      Text {
        id: fxValue
        anchors.right: fxReset.left
        anchors.rightMargin: Style.spacing.xs
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(44)
        horizontalAlignment: Text.AlignRight
        textFormat: Text.PlainText
        text: Fx.formatNum(fxSlider.liveValue)
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Button {
        id: fxReset
        anchors.right: parent.right
        anchors.rightMargin: Style.spacing.controlPaddingX
        anchors.verticalCenter: parent.verticalCenter
        iconText: "\uDB82\uDD9B"
        foreground: Commons.Color.popups.text
        tooltipText: strings.t("fx.reset")
        onClicked: root.videoReset(fieldKey)
      }
    }
  }

  // Equalizer: its own title, the presets on a row of their own (they wrap
  // rather than run into the title), then ten compact vertical bands.
  PanelSectionHeader {
    text: strings.t("fx.eq")
    foreground: Commons.Color.popups.text
  }

  // Presets and the reset-to-default button share one row.
  Row {
    leftPadding: Style.spacing.controlPaddingX
    spacing: Style.spacing.xs

    Repeater {
      model: Fx.presetNames
      delegate: Button {
        required property string modelData
        text: strings.t("fx.preset." + modelData)
        foreground: Commons.Color.popups.text
        onClicked: root.eqPreset(modelData)
      }
    }
    Button {
      iconText: "\uDB82\uDD9B"
      foreground: Commons.Color.popups.text
      tooltipText: strings.t("fx.reset")
      onClicked: root.eqReset()
    }
  }

  Row {
    id: bands
    width: parent.width
    leftPadding: Style.spacing.controlPaddingX
    readonly property real cell: Math.floor((width - 2 * Style.spacing.controlPaddingX) / Fx.eqCount)

    Repeater {
      model: Fx.eqCount
      delegate: Column {
        id: band
        required property int index
        width: bands.cell
        spacing: Style.spacing.xxs

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: (bandSlider.liveValue > 0 ? "+" : "") + Math.round(bandSlider.liveValue)
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        // The kit's slider is horizontal; turned a quarter so the band reads
        // bottom (cut) to top (boost).
        Item {
          width: parent.width
          height: Style.space(96)

          PanelSlider {
            id: bandSlider
            bar: root.bar
            anchors.centerIn: parent
            width: parent.height
            height: parent.width
            rotation: -90
            minimum: Fx.eqMin
            maximum: Fx.eqMax
            step: 0.5
            fillColor: Commons.Color.accent
            knobColor: Commons.Color.popups.text
            value: Number(root.fx.eq[band.index])
            onMoved: function(v) { root.eqMoved(band.index, v) }
            onReleased: function(v) { root.eqReleased(band.index, v) }
          }
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          // 1889 -> "1.9k", 15011 -> "15k": one decimal at most, so ten labels fit a row.
          text: Fx.eqFreqs[band.index] >= 1000 ? (Math.round(Fx.eqFreqs[band.index] / 100) / 10) + "k" : String(Fx.eqFreqs[band.index])
          color: Commons.Color.popups.text
          opacity: 0.6
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
