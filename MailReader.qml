import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "MailText.js" as MailText

// Shows one conversation as plain text: earlier messages folded to a line,
// the latest one open, and the reply box docked below it.
Item {
  id: reader
  required property var app
  property bool standalone: false
  readonly property var mail: app.currentEmail
  readonly property var parts: app.emailParts(mail)
  readonly property string provider: mail && mail.provider === "hey" ? "HEY" : "Gmail"
  readonly property bool canReply: !!mail && !mail.notification && !!mail.threadId
  property var folded: ({})
  // The text the reader has a selection in, for Ctrl+C.
  property var selectionOwner: null

  readonly property string loadState: app.fetcher.stateOf(mail)
  readonly property bool failed: loadState.length > 0 && loadState !== "loading"
  readonly property bool loadable: app.fetcher.supported(mail)
  readonly property string mailKey: app.emailKey(mail)
  onMailKeyChanged: { folded = ({}); selectionOwner = null; flick.contentY = 0 }

  function isOpen(index) { return folded[index] !== undefined ? folded[index] : index === parts.length - 1 }
  function toggle(index) { var next = Object.assign({}, folded); next[index] = !isOpen(index); folded = next }
  function scrollBy(amount) { flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + amount)) }
  function page(direction) { scrollBy(direction * flick.height * 0.85) }
  function edge(end) { scrollBy(end ? flick.contentHeight : -flick.contentHeight) }
  function copySelection() {
    if (!selectionOwner || !selectionOwner.selectedText) return false
    selectionOwner.copy()
    return true
  }

  Text {
    textFormat: Text.PlainText
    anchors.centerIn: parent
    width: Math.min(implicitWidth, parent.width - Style.space(32))
    visible: !reader.mail
    text: reader.app.t("Select a message to read it.")
    color: reader.app.softText
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
    horizontalAlignment: Text.AlignHCenter
  }

  Item {
    id: actions
    visible: !!reader.mail
    anchors { left: parent.left; right: parent.right; top: parent.top }
    height: Math.max(leading.implicitHeight, trailing.implicitHeight)
    Row {
      id: leading
      spacing: Style.space(6)
      Button { visible: reader.standalone; iconText: "󰁍"; text: reader.app.t("List"); onClicked: reader.app.closeReader() }
      Text {
        textFormat: Text.PlainText
        visible: reader.standalone
        anchors.verticalCenter: parent.verticalCenter
        text: reader.app.tf("%1 of %2", [reader.app.selectedEmailIndex + 1, reader.app.listedEmails.length])
        color: reader.app.softText
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Button { visible: !reader.standalone && reader.canReply; iconText: "󰑚"; text: reader.app.t("Reply"); bordered: true; onClicked: reader.app.openReply() }
    }
    Row {
      id: trailing
      anchors.right: parent.right
      spacing: Style.space(6)
      Button { visible: reader.standalone && reader.canReply; iconText: "󰑚"; text: reader.app.t("Reply"); bordered: true; onClicked: reader.app.openReply() }
      Button { iconText: "󰏌"; text: reader.provider; tooltipText: reader.app.tf("Open in %1", [reader.provider]); onClicked: reader.app.openSelectedEmail() }
    }
  }

  Text {
    textFormat: Text.PlainText
    id: subject
    visible: !!reader.mail
    anchors { left: parent.left; right: parent.right; top: actions.bottom; topMargin: Style.space(12) }
    text: reader.mail ? (reader.mail.subject || reader.app.t("noSubject")) : ""
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.heading
    font.bold: true
    wrapMode: Text.Wrap
    maximumLineCount: 3
    elide: Text.ElideRight
  }

  TextMetrics { id: column74; font.family: Style.font.family; font.pixelSize: Style.font.body; text: "0".repeat(74) }

  Flickable {
    id: flick
    visible: !!reader.mail
    anchors { left: parent.left; right: parent.right; top: subject.bottom; topMargin: Style.space(8); bottom: dock.active ? dock.top : parent.bottom; bottomMargin: dock.active ? Style.space(8) : 0 }
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: conversation.implicitHeight
    onContentHeightChanged: contentY = Math.max(0, Math.min(contentY, contentHeight - height))

    Column {
      id: conversation
      width: flick.width

      Repeater {
        model: reader.parts.length
        Column {
          id: part
          required property int index
          readonly property var message: reader.parts[index] || ({})
          readonly property bool open: reader.isOpen(index)
          width: conversation.width

          Item {
            width: parent.width
            height: heading.implicitHeight + Style.space(14)
            Rectangle { anchors.fill: parent; radius: Style.cornerRadius; color: headingArea.containsMouse ? Style.hoverFill : "transparent" }
            Row {
              id: heading
              anchors { left: parent.left; right: sent.left; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
              spacing: Style.space(8)
              Text {
                textFormat: Text.PlainText
                id: author
                width: Math.min(implicitWidth, heading.width * (part.open ? 1 : 0.5))
                text: (reader.parts.length > 1 ? (part.open ? "󰅀 " : "󰅂 ") : "") + String(part.message.from || "")
                color: part.open ? Commons.Color.popups.text : reader.app.softText
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: part.open
                elide: Text.ElideRight
              }
              Text {
                textFormat: Text.PlainText
                visible: !part.open
                width: Math.max(0, heading.width - author.width - heading.spacing)
                text: part.open ? "" : MailText.preview(part.message.text)
                color: reader.app.softText
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                elide: Text.ElideRight
                maximumLineCount: 1
              }
            }
            Text {
              textFormat: Text.PlainText
              id: sent
              anchors { right: parent.right; verticalCenter: parent.verticalCenter }
              width: Math.min(implicitWidth, parent.width * 0.45)
              text: String(part.message.date || "")
              color: reader.app.softText
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
            MouseArea {
              id: headingArea
              anchors.fill: parent
              enabled: reader.parts.length > 1
              hoverEnabled: enabled
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: reader.toggle(part.index)
            }
          }

          // Folded messages have no text laid out at all.
          Loader {
            width: parent.width
            active: part.open
            visible: active
            sourceComponent: Column {
              id: letter
              readonly property var content: MailText.split(part.message.text)
              readonly property string messageKey: reader.mailKey + "\u0001" + part.index
              property string quotedShownFor: ""
              readonly property bool quotedShown: quotedShownFor === messageKey
              width: conversation.width
              spacing: Style.space(8)
              bottomPadding: Style.space(12)
              Text {
                textFormat: Text.PlainText
                visible: text.length > 0 && part.index === reader.parts.length - 1
                width: parent.width
                text: reader.app.recipientLine(reader.mail)
                color: reader.app.softText
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
              TextEdit {
                id: letterText
                visible: text.length > 0
                textFormat: TextEdit.PlainText
                readOnly: true
                activeFocusOnPress: false
                selectByMouse: true
                persistentSelection: true
                width: Math.min(parent.width, column74.advanceWidth)
                text: letter.content.text + (letter.quotedShown ? "\n\n" + letter.content.quoted : "")
                wrapMode: TextEdit.Wrap
                color: Commons.Color.popups.text
                selectionColor: Commons.Color.accent
                selectedTextColor: Commons.Color.popups.background
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                onSelectedTextChanged: {
                  if (!selectedText) return
                  if (reader.selectionOwner && reader.selectionOwner !== letterText) reader.selectionOwner.deselect()
                  reader.selectionOwner = letterText
                }
                Component.onDestruction: if (reader.selectionOwner === letterText) reader.selectionOwner = null
              }
              Button {
                visible: letter.content.quoted.length > 0
                text: letter.quotedShown ? reader.app.t("Hide quoted text") : reader.app.t("Show quoted text")
                bordered: true
                fontSize: Style.font.bodySmall
                onClicked: letter.quotedShownFor = letter.quotedShown ? "" : letter.messageKey
              }
              MailPictures { width: parent.width; app: reader.app; mail: reader.mail; message: part.message }
              Text {
                textFormat: Text.PlainText
                visible: letter.content.shortened
                width: parent.width
                text: reader.app.tf("Message shortened. Open it in %1 to read the rest.", [reader.provider])
                color: reader.app.softText
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.WordWrap
              }
            }
          }
          Rectangle { width: parent.width; height: 1; visible: part.index < reader.parts.length - 1; color: reader.app.lineColor }
        }
      }

      // Nothing but the preview is on this computer yet.
      Column {
        visible: reader.parts.length === 0
        width: parent.width
        spacing: Style.space(10)
        topPadding: Style.space(6)
        Item {
          width: parent.width
          height: previewAuthor.implicitHeight
          Text {
            textFormat: Text.PlainText
            id: previewAuthor
            anchors { left: parent.left; right: previewDate.left; rightMargin: Style.space(8) }
            text: reader.mail ? String(reader.mail.from || "") : ""
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            textFormat: Text.PlainText
            id: previewDate
            anchors { right: parent.right; baseline: previewAuthor.baseline }
            text: reader.app.displayDate(reader.mail)
            color: reader.app.softText
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
        Text {
          textFormat: Text.PlainText
          width: Math.min(parent.width, column74.advanceWidth)
          text: reader.mail ? String(reader.mail.snippet || "").slice(0, 4000) : ""
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
        Rectangle {
          visible: !!reader.mail && !reader.mail.notification && !reader.app.fetcher.arriving(reader.mail)
          width: Math.min(parent.width, column74.advanceWidth)
          height: notice.implicitHeight + Style.space(24)
          radius: Style.cornerRadius
          color: "transparent"
          border.width: 1
          border.color: reader.app.lineColor
          Column {
            id: notice
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Style.space(12) }
            spacing: Style.space(10)
            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: reader.mail && reader.mail.bodyState === "too-large" || reader.loadState === "too-large" ? reader.app.t("bodyTooLarge")
                : !reader.app.downloadBodies ? reader.app.t("bodyNotCached")
                : reader.loadState === "browser-closed" && reader.app.bridgeNeedsUpdate ? reader.app.t("Enable or reload Mailbox Local Bridge in chrome://extensions.")
                : !reader.loadable ? reader.app.tf("Only the preview is on this computer. Open the message in %1 once to read it here.", [reader.provider])
                : reader.loadState === "browser-closed" ? reader.app.tf("Open %1 to load this message here.", [reader.app.browserDisplayName(reader.app.bridgeBrowserTarget || reader.app.bridgeDefaultBrowser)])
                : reader.failed ? reader.app.t("The message could not be loaded.") : reader.app.t("Loading the message…")
              color: reader.app.softText
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              wrapMode: Text.WordWrap
            }
            Row {
              visible: !reader.loadable || reader.failed
              spacing: Style.space(8)
              Button { visible: reader.loadable; iconText: "󰑐"; text: reader.app.t("Try again"); bordered: true; onClicked: reader.app.fetcher.retry() }
              Button { iconText: "󰏌"; text: reader.app.tf("Open in %1", [reader.provider]); bordered: true; onClicked: reader.app.openSelectedEmail() }
            }
          }
        }
      }
    }
  }

  Loader {
    id: dock
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
    active: reader.app.replyOpen
    visible: active
    sourceComponent: ReplyDock { app: reader.app; room: reader.height }
  }
}
