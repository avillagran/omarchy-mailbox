import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The reply box under the message being answered. The text lives in the panel,
// so it survives changing the view; sending stays in Gmail or HEY.
Item {
  id: dock
  required property var app
  // Height of the pane it shares with the message, which keeps most of it.
  property real room: Style.space(620)
  readonly property bool editing: replyEditor.activeFocus
  implicitHeight: column.implicitHeight + Style.space(10)

  function focusEditor() { replyEditor.forceActiveFocus() }
  function loadText() {
    if (replyEditor.text === app.replyText) return
    replyEditor.text = app.replyText
    replyEditor.resetHistory()
    replyEditor.cursorPosition = replyEditor.text.length
  }
  Component.onCompleted: { loadText(); Qt.callLater(focusEditor) }
  Connections {
    target: dock.app
    function onReplyTextChanged() { dock.loadText() }
    function onReplyFocusRequested() { dock.focusEditor() }
  }

  property var pasteContext: null
  Process {
    id: pasteReplyProc
    command: ["node", Qt.resolvedUrl("bin/mailbox-paste.js").toString().replace("file://", "")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var context = dock.pasteContext
        if (!context || !dock.app.replyOpen || context.generation !== dock.app.replyGeneration || context.text !== replyEditor.text) return
        try {
          var value = JSON.parse(text)
          if (typeof value.text !== "string") return
          replyEditor.select(context.start, context.end)
          replyEditor.replaceSelection(value.text)
        } catch (_) {}
      }
    }
  }
  function pasteReply() {
    if (pasteReplyProc.running) return
    dock.pasteContext = { generation: app.replyGeneration, text: replyEditor.text, start: replyEditor.selectionStart, end: replyEditor.selectionEnd }
    pasteReplyProc.running = true
  }

  Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Commons.Color.accent }
  Column {
    id: column
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
    spacing: Style.space(8)
    Text {
      textFormat: Text.PlainText
      width: parent.width
      text: "󰑚 " + dock.app.tf("Reply to %1", [dock.app.replyEmail ? String(dock.app.replyEmail.from || "") : ""])
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }
    Rectangle {
      width: parent.width
      height: Math.max(Style.space(64), Math.min(Style.space(180), dock.room * 0.22))
      radius: Style.cornerRadius
      color: Style.hoverFill
      border.width: 1
      border.color: replyEditor.activeFocus ? Commons.Color.accent : dock.app.lineColor
      Flickable {
        id: scroll
        anchors.fill: parent
        anchors.margins: Style.space(8)
        clip: true
        contentWidth: width
        contentHeight: replyEditor.height
        boundsBehavior: Flickable.StopAtBounds
        KeyboardEditor {
          id: replyEditor
          width: scroll.width
          height: Math.max(scroll.height, contentHeight)
          wrapMode: TextEdit.Wrap
          color: Commons.Color.popups.text
          selectionColor: Commons.Color.accent
          selectedTextColor: Commons.Color.popups.background
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          onTextChanged: dock.app.editReply(text)
          onCloseRequested: dock.app.closeReply()
          onSubmitRequested: dock.app.sendReplyToBrowser()
          onPasteRequested: dock.pasteReply()
          onCursorRectangleChanged: {
            var top = cursorRectangle.y, bottom = top + cursorRectangle.height
            if (top < scroll.contentY) scroll.contentY = top
            else if (bottom > scroll.contentY + scroll.height) scroll.contentY = bottom - scroll.height
          }
        }
      }
      Text {
        textFormat: Text.PlainText
        anchors { left: parent.left; top: parent.top; margins: Style.space(8) }
        visible: replyEditor.text.length === 0
        text: dock.app.t("Write your reply…")
        color: dock.app.softText
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }
    Item {
      width: parent.width
      height: buttons.implicitHeight
      Text {
        textFormat: Text.PlainText
        anchors { left: parent.left; right: buttons.left; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
        text: dock.app.replyState || dock.app.t("Mailbox opens the reply in your account with this text. Review it there and press Send.")
        color: dock.app.softText
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
      Row {
        id: buttons
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Style.space(6)
        Button { iconText: "󰆴"; tooltipText: dock.app.t("Discard draft"); onClicked: dock.app.discardReply() }
        Button { text: dock.app.t("Close"); onClicked: dock.app.closeReply() }
        Button {
          text: dock.app.replyEmail && dock.app.replyEmail.provider === "hey" ? dock.app.t("Reply in HEY") : dock.app.t("Reply in Gmail")
          iconText: "󰒊"
          tooltipText: "Ctrl+Enter"
          bordered: true
          enabled: dock.app.replyText.trim().length > 0 && !dock.app.replyOpening
          opacity: enabled ? 1 : 0.5
          onClicked: dock.app.sendReplyToBrowser()
        }
      }
    }
  }
}
