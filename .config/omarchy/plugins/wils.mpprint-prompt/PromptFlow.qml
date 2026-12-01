import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Overlay summoned by `mpprint` (a CUPS job needs PaperCut credentials).
//
// Contract (payload JSON passed to open()):
//   { printer, document, username?, message?, save?, resultFile }
// resultFile is a caller-owned path (mode 0600, empty). The overlay writes exactly one JSON
// object to it when the user answers:
//   { "action": "submit", "username": s, "password": s, "save": bool }
//   { "action": "cancel" }
// Several requests may arrive at once; they are shown one at a time in arrival order.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property var pending: []
  property var current: null
  readonly property bool opened: current !== null

  property string fontFamily: Style.font.menuFamily
  property color accent: Commons.Color.polkit.accent
  property color background: Commons.Color.polkit.background
  property color foreground: Commons.Color.polkit.text
  property color textError: Commons.Color.polkit.textError
  property color scrim: Commons.Color.polkit.scrim
  property var borderSpec: Border.surfaceSpec("polkit", "border", Commons.Color.polkit.border, Math.max(1, Style.space(2)), "border-alpha")
  readonly property int cornerRadius: Style.cornerRadius

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open(payloadJson) {
    var req = null
    try { req = JSON.parse(payloadJson || "{}") } catch (e) { console.warn("mpprint-prompt: bad payload"); return }
    if (!req || typeof req.resultFile !== "string" || req.resultFile === "") {
      console.warn("mpprint-prompt: payload without resultFile")
      return
    }
    pending = pending.concat([{
      printer: String(req.printer || ""),
      document: String(req.document || ""),
      username: String(req.username || ""),
      message: String(req.message || ""),
      save: req.save !== false,
      resultFile: req.resultFile
    }])
    if (current === null) showNext()
  }

  function close() { dismissAll() }
  function toggle() { if (opened) dismissAll() }

  function showNext() {
    if (pending.length === 0) {
      current = null
      if (root.shell && typeof root.shell.hide === "function")
        root.shell.hide((root.manifest && root.manifest.id) || "wils.mpprint-prompt")
      return
    }
    var next = pending[0]
    pending = pending.slice(1)
    userField.text = next.username
    passField.text = ""
    saveToggle.checked = next.save
    current = next
    Qt.callLater(function() { (userField.text === "" ? userField : passField).forceActiveFocus() })
  }

  function answer(obj) {
    if (current === null) return
    resultFile.path = current.resultFile
    resultFile.setText(JSON.stringify(obj))
    passField.text = ""
    Qt.callLater(showNext)
  }

  function dismissAll() {
    // Everything unanswered is a cancel, so no waiting job is left hanging.
    var all = (current ? [current] : []).concat(pending)
    pending = []
    for (var i = 0; i < all.length; i++) {
      current = all[i]
      answer({ action: "cancel" })
    }
  }

  function submit() {
    if (userField.text.trim() === "" || passField.text === "") return
    answer({ action: "submit", username: userField.text.trim(), password: passField.text, save: saveToggle.checked })
  }

  FileView {
    id: resultFile
    atomicWrites: false
    printErrors: true
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "wils-mpprint-prompt"

    Rectangle { anchors.fill: parent; color: root.scrim }
    MouseArea { anchors.fill: parent }

    BorderSurface {
      id: card
      width: Math.min(Style.space(380), panel.width - Style.gapsOut * 2)
      height: card.contentTopInset + card.contentBottomInset + column.implicitHeight
      anchors.centerIn: parent
      radius: root.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.spacing.panelPadding

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) { root.answer({ action: "cancel" }); event.accepted = true }
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: card.contentTopInset
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        spacing: Style.space(12)

        Row {
          spacing: Style.space(10)
          Text {
            text: "\uf023"
            color: root.current && root.current.message !== "" ? root.textError : root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: root.current ? strings.t("subtitle").arg(root.current.document).arg(root.current.printer) : ""
          color: root.foreground
          opacity: 0.7
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideMiddle
          maximumLineCount: 2
          wrapMode: Text.WrapAnywhere
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: text !== ""
          text: root.current ? root.current.message : ""
          color: root.textError
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
        }

        TextField {
          id: userField
          width: parent.width
          placeholderText: strings.t("username")
          foreground: root.foreground
          accent: root.accent
          font.family: root.fontFamily
          Keys.onReturnPressed: passField.forceActiveFocus()
          Keys.onEnterPressed: passField.forceActiveFocus()
        }

        TextField {
          id: passField
          width: parent.width
          password: true
          placeholderText: strings.t("password")
          foreground: root.foreground
          accent: root.accent
          font.family: root.fontFamily
          Keys.onReturnPressed: root.submit()
          Keys.onEnterPressed: root.submit()
        }

        Toggle {
          id: saveToggle
          width: parent.width
          label: strings.t("save")
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          onClicked: checked = !checked
        }

        Item {
          width: parent.width
          height: Style.space(34)

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            visible: root.pending.length > 0
            text: strings.t("queued").arg(root.pending.length)
            color: root.foreground
            opacity: 0.6
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(10)

            Button {
              text: strings.t("cancelJob")
              bordered: true
              focusable: true
              foreground: root.textError
              accent: root.textError
              fontFamily: root.fontFamily
              onClicked: root.answer({ action: "cancel" })
            }
            Button {
              text: strings.t("print")
              bordered: true
              focusable: true
              selected: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.submit()
            }
          }
        }
      }
    }
  }
}
