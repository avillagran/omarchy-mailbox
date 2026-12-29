import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// One picture over the whole view: fit to it, zoom with the wheel or +/-,
// drag to move, arrows for the next one.
Rectangle {
  id: viewer
  required property var app
  readonly property var pictures: app.viewerPictures
  readonly property int index: app.viewerIndex
  readonly property var current: pictures[index] || null
  readonly property var full: current ? app.fetcher.pictureOf(app.viewerMail, current.message, current.image, "full") : null
  readonly property var thumb: current ? app.fetcher.pictureOf(app.viewerMail, current.message, current.image, "thumb") : null
  readonly property var picture: full && full.state === "ok" ? full : thumb && thumb.state === "ok" ? thumb : null
  property real zoom: 1
  color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 1)

  onCurrentChanged: { zoom = 1; if (current) app.fetcher.wantPictures(app.viewerMail, [{ message: current.message, image: current.image }], "full") }
  Component.onCompleted: if (current) app.fetcher.wantPictures(app.viewerMail, [{ message: current.message, image: current.image }], "full")

  function step(direction) { var next = index + direction; if (next >= 0 && next < pictures.length) app.viewerIndex = next }
  function zoomTo(value, x, y) {
    var before = zoom, after = Math.max(1, Math.min(8, value))
    if (after === before) return
    var px = (stage.contentX + x - canvas.offsetX) / before, py = (stage.contentY + y - canvas.offsetY) / before
    zoom = after
    stage.contentX = Math.max(0, Math.min(stage.contentWidth - stage.width, px * after + canvas.offsetX - x))
    stage.contentY = Math.max(0, Math.min(stage.contentHeight - stage.height, py * after + canvas.offsetY - y))
  }
  function zoomBy(factor) { zoomTo(zoom * factor, stage.width / 2, stage.height / 2) }

  // Nothing behind the picture reacts while it is open.
  MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: function(wheel) { wheel.accepted = true } }

  Item {
    id: bar
    anchors { left: parent.left; right: parent.right; top: parent.top }
    height: tools.implicitHeight
    Text {
      textFormat: Text.PlainText
      anchors { left: parent.left; right: tools.left; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
      text: viewer.current ? String(viewer.current.name || viewer.app.t("noSubject")) : ""
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideMiddle
    }
    Row {
      id: tools
      anchors.right: parent.right
      spacing: Style.space(4)
      Button { visible: viewer.pictures.length > 1; iconText: "󰁍"; enabled: viewer.index > 0; onClicked: viewer.step(-1) }
      Text {
        textFormat: Text.PlainText
        visible: viewer.pictures.length > 1
        anchors.verticalCenter: parent.verticalCenter
        text: viewer.app.tf("%1 of %2", [viewer.index + 1, viewer.pictures.length])
        color: viewer.app.softText
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Button { visible: viewer.pictures.length > 1; iconText: "󰁔"; enabled: viewer.index < viewer.pictures.length - 1; onClicked: viewer.step(1) }
      Button { iconText: "󰍴"; enabled: viewer.zoom > 1; onClicked: viewer.zoomBy(1 / 1.5) }
      Button { iconText: "󰐕"; enabled: viewer.zoom < 8; onClicked: viewer.zoomBy(1.5) }
      Button { iconText: "󰅖"; tooltipText: viewer.app.t("Close"); onClicked: viewer.app.closeViewer() }
    }
  }

  Flickable {
    id: stage
    anchors { left: parent.left; right: parent.right; top: bar.bottom; topMargin: Style.space(8); bottom: parent.bottom }
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: Math.max(width, canvas.width)
    contentHeight: Math.max(height, canvas.height)
    Image {
      id: canvas
      // The small copy stands in at the size of the large one until it arrives.
      readonly property var shape: viewer.picture || ({ width: 1, height: 1 })
      readonly property real room: Math.min(stage.width / shape.width, stage.height / shape.height)
      readonly property real fit: viewer.full && viewer.full.state === "ok" ? Math.min(1.5, room) : room
      readonly property real offsetX: Math.max(0, (stage.width - width) / 2)
      readonly property real offsetY: Math.max(0, (stage.height - height) / 2)
      x: offsetX
      y: offsetY
      width: shape.width * fit * viewer.zoom
      height: shape.height * fit * viewer.zoom
      visible: !!viewer.picture
      source: viewer.picture ? "file://" + viewer.picture.path : ""
      sourceSize: Qt.size(2560, 2560)
      fillMode: Image.PreserveAspectFit
      cache: false
      asynchronous: true
      smooth: true
      mipmap: true
    }
    MouseArea {
      width: stage.contentWidth
      height: stage.contentHeight
      cursorShape: viewer.zoom > 1 ? Qt.OpenHandCursor : Qt.ArrowCursor
      onDoubleClicked: function(mouse) { viewer.zoomTo(viewer.zoom > 1 ? 1 : 2.5, mouse.x - stage.contentX, mouse.y - stage.contentY) }
      onWheel: function(wheel) { viewer.zoomTo(viewer.zoom * (wheel.angleDelta.y > 0 ? 1.2 : 1 / 1.2), wheel.x - stage.contentX, wheel.y - stage.contentY); wheel.accepted = true }
    }
  }
  Text {
    textFormat: Text.PlainText
    anchors.centerIn: stage
    width: stage.width - Style.space(32)
    visible: !viewer.picture
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WordWrap
    text: viewer.full && viewer.full.state === "failed" ? viewer.app.t("This image could not be loaded.") : "󰋩"
    color: viewer.app.softText
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
}
