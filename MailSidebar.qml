import QtQuick
import qs.Commons
import qs.Commons as Commons

// Inboxes and accounts, shown when the window is wide enough for them.
Item {
  id: side
  required property var app

  component Entry: Rectangle {
    id: entry
    property string icon: ""
    property string label: ""
    property int count: 0
    property bool current: false
    property color tint: "transparent"
    signal picked()
    width: parent ? parent.width : 0
    height: Style.space(28)
    radius: Style.cornerRadius
    color: current ? side.app.selectedFill : area.containsMouse ? Style.hoverFill : "transparent"
    Rectangle {
      id: mark
      anchors { left: parent.left; leftMargin: Style.space(8); verticalCenter: parent.verticalCenter }
      width: Style.space(26)
      height: Style.space(16)
      radius: Style.cornerRadius
      color: Qt.rgba(entry.tint.r, entry.tint.g, entry.tint.b, entry.tint.a * 0.3)
      Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: entry.icon; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: entry.tint.a > 0 ? Style.font.caption : Style.font.icon }
    }
    Text {
      textFormat: Text.PlainText
      anchors { left: mark.right; leftMargin: Style.space(8); right: total.left; rightMargin: Style.space(4); verticalCenter: parent.verticalCenter }
      text: entry.label
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: entry.current
      elide: Text.ElideRight
    }
    Text { id: total; textFormat: Text.PlainText; anchors { right: parent.right; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter } text: entry.count > 0 ? String(entry.count) : ""; color: side.app.softText; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: entry.picked() }
  }

  Flickable {
    anchors.fill: parent
    contentHeight: entries.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Column {
      id: entries
      width: parent.width
      Entry { icon: "󰚇"; label: side.app.t("All"); count: side.app.totalUnread; current: side.app.selectedAccount === "__all__" && !side.app.inboxZero && !side.app.draftsOnly; onPicked: side.app.showFolder("all") }
      Entry { icon: "󰮒"; label: side.app.t("Unread"); count: side.app.totalUnread; current: side.app.inboxZero && !side.app.draftsOnly; onPicked: side.app.showFolder("unread") }
      Entry { icon: "󰏫"; label: side.app.t("Drafts"); count: side.app.draftCount; current: side.app.draftsOnly; onPicked: side.app.showFolder("drafts") }
      Text {
        textFormat: Text.PlainText
        visible: side.app.accounts.length > 0
        leftPadding: Style.space(8); topPadding: Style.space(14); bottomPadding: Style.space(4)
        text: side.app.t("Accounts")
        color: side.app.softText
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Repeater {
        model: side.app.accounts
        Entry {
          required property var modelData
          icon: String(modelData.initials || "?")
          label: String(modelData.label || modelData.email)
          count: Number(modelData.unread || 0)
          tint: side.app.badgeColor(modelData.color)
          current: side.app.selectedAccount === modelData.email
          onPicked: side.app.selectAccount(modelData.email)
        }
      }
    }
  }
}
