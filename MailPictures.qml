import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Pictures and files of one message, below its text. Pictures that belong to
// the message show at once. Remote ones can tell the sender that the message
// was opened, so they wait for a click.
Column {
  id: gallery
  required property var app
  required property var mail
  required property var message
  readonly property var images: (message.images || []).map(function(image, index) { return Object.assign({ image: index, message: gallery.message.at }, image) })
  readonly property var own: images.filter(function(image) { return image.kind !== "remote" })
  readonly property var remote: images.filter(function(image) { return image.kind === "remote" })
  readonly property var files: message.files || []
  // Said for one message only: this gallery is reused for the next one read.
  readonly property string messageKey: app.emailKey(mail) + "\u0001" + message.at
  property string remoteShownFor: ""
  readonly property bool remoteShown: remoteShownFor === messageKey
  readonly property var shown: remoteShown ? own.concat(remote) : own
  spacing: Style.space(8)
  visible: images.length + files.length > 0

  // Later, once the message and its pictures have both changed.
  onShownChanged: Qt.callLater(load)
  onMessageKeyChanged: Qt.callLater(load)
  Component.onCompleted: Qt.callLater(load)
  Connections { target: gallery.app; function onReadingChanged() { Qt.callLater(gallery.load) } }
  function load() { if (shown.length) app.fetcher.wantPictures(mail, shown.map(function(image) { return { message: image.message, image: image.image } }), "thumb") }

  Flow {
    width: parent.width
    spacing: Style.space(8)
    visible: gallery.shown.length > 0
    Repeater {
      model: gallery.shown
      Rectangle {
        id: tile
        required property var modelData
        required property int index
        readonly property var picture: gallery.app.fetcher.pictureOf(gallery.mail, modelData.message, modelData.image, "thumb")
        readonly property bool ready: !!picture && picture.state === "ok"
        height: Style.space(120)
        width: ready ? Math.max(Style.space(72), Math.min(gallery.width, Style.space(240), height * picture.width / picture.height)) : Style.space(150)
        radius: Style.cornerRadius
        color: tileArea.containsMouse ? Style.hoverFill : "transparent"
        border.width: 1
        border.color: tileArea.containsMouse ? Commons.Color.accent : gallery.app.lineColor
        clip: true
        Image {
          anchors { fill: parent; margins: 1 }
          visible: tile.ready
          source: tile.ready ? "file://" + tile.picture.path : ""
          sourceSize.height: Math.ceil(height * 2)
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          smooth: true
        }
        Text {
          textFormat: Text.PlainText
          anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Style.space(8) }
          visible: !tile.ready
          horizontalAlignment: Text.AlignHCenter
          text: (tile.picture && tile.picture.state === "failed" ? "󰋮" : "󰋩") + "\n" + (tile.modelData.name || "")
          color: gallery.app.softText
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WrapAnywhere
          maximumLineCount: 4
          elide: Text.ElideRight
        }
        MouseArea { id: tileArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: gallery.app.viewPictures(gallery.mail, gallery.shown, tile.index) }
      }
    }
  }
  Button {
    visible: gallery.remote.length > 0 && !gallery.remoteShown
    iconText: "󰋩"
    text: gallery.app.tf("Show images (%1)", [gallery.remote.length])
    bordered: true
    fontSize: Style.font.bodySmall
    onClicked: gallery.remoteShownFor = gallery.messageKey
  }
  Flow {
    width: parent.width
    spacing: Style.space(8)
    visible: gallery.files.length > 0
    Repeater {
      model: gallery.files
      Button {
        required property var modelData
        iconText: "󰈙"
        text: String(modelData.name).slice(0, 60) + (modelData.size ? "  " + modelData.size : "")
        tooltipText: gallery.app.tf("Open in %1", ["Gmail"])
        bordered: true
        fontSize: Style.font.bodySmall
        onClicked: gallery.app.openSelectedEmail()
      }
    }
  }
}
