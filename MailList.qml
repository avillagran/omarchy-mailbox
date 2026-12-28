import QtQuick
import qs.Commons
import qs.Commons as Commons

// The message list. Only the rows on screen exist, so a full cache of several
// accounts costs the same as a short one.
ListView {
  id: list
  required property var app
  readonly property int count_: app.listedEmails.length

  clip: true
  reuseItems: true
  boundsBehavior: Flickable.StopAtBounds
  keyNavigationEnabled: false
  highlightFollowsCurrentItem: false
  currentIndex: -1

  // The cache is read again every few seconds. Growing and shrinking a model
  // of empty slots keeps the scroll position; replacing the model resets it.
  model: ListModel { id: slots }
  function syncSlots() {
    if (slots.count > count_) slots.remove(count_, slots.count - count_)
    while (slots.count < count_) slots.append({ slot: slots.count })
  }
  onCount_Changed: syncSlots()
  Component.onCompleted: { syncSlots(); Qt.callLater(list.showSelected) }

  function showSelected() {
    if (app.selectedEmailIndex >= 0 && app.selectedEmailIndex < count) list.positionViewAtIndex(app.selectedEmailIndex, app.selectedEmailIndex === 0 ? ListView.Beginning : ListView.Contain)
  }

  delegate: Item {
    id: row
    required property int index
    readonly property var mail: list.app.listedEmails[index] || ({})
    readonly property bool selected: list.app.selectedEmailIndex === index
    readonly property bool firstOfDay: index === 0 || list.app.dayKey(list.app.listedEmails[index - 1]) !== list.app.dayKey(mail)
    readonly property string day: firstOfDay ? list.app.dayLabel(mail) : ""
    readonly property color strong: Commons.Color.popups.text
    readonly property color soft: list.app.softText

    width: list.width
    height: body.height + (day ? dayText.implicitHeight + Style.space(14) : 0)

    Text {
      textFormat: Text.PlainText
      id: dayText
      visible: row.day !== ""
      anchors { left: parent.left; right: parent.right; bottom: body.top; leftMargin: Style.space(8); bottomMargin: Style.space(4) }
      text: row.day
      color: row.soft
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Rectangle {
      id: body
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
      height: lines.implicitHeight + Style.space(14)
      radius: Style.cornerRadius
      color: row.selected ? list.app.selectedFill : pointer.containsMouse ? Style.hoverFill : "transparent"

      Rectangle {
        id: tag
        anchors { left: parent.left; leftMargin: Style.space(8); top: lines.top }
        width: Style.space(28)
        height: tagText.implicitHeight + Style.space(2)
        radius: Style.cornerRadius
        readonly property color tint: list.app.badgeColor(row.mail.color)
        color: Qt.rgba(tint.r, tint.g, tint.b, 0.3)
        Text {
          textFormat: Text.PlainText
          id: tagText
          anchors.centerIn: parent
          text: row.mail.notification ? "󰇮" : String(row.mail.initials || "")
          color: row.strong
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Column {
        id: lines
        anchors { left: tag.right; right: parent.right; leftMargin: Style.space(8); rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
        spacing: Style.space(1)
        Item {
          width: parent.width
          height: sender.implicitHeight
          Text {
            textFormat: Text.PlainText
            id: sender
            anchors { left: parent.left; right: when.left; rightMargin: Style.space(8) }
            text: (list.app.hasDraft(row.mail) ? "󰏫 " : "") + String(row.mail.from || "")
            color: row.mail.read ? row.soft : row.strong
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: !row.mail.read
            elide: Text.ElideRight
          }
          Text {
            textFormat: Text.PlainText
            id: when
            anchors { right: parent.right; baseline: sender.baseline }
            text: list.app.displayDate(row.mail)
            color: row.soft
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: row.mail.subject || list.app.t("noSubject")
          color: row.mail.read ? row.soft : row.strong
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: !row.mail.read
          elide: Text.ElideRight
          maximumLineCount: 1
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: String(row.mail.snippet || "").slice(0, 300)
          color: row.soft
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
          maximumLineCount: 1
        }
      }

      MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: list.app.readEmail(row.index)
      }
    }
  }
}
