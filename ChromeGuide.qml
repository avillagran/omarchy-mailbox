import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Guided Chrome connection. Google Chrome accepts this extension only from its
// own Extensions page, so this window walks through the three clicks and ticks
// each step off from Chrome's profile state. Nothing here needs elevation.
Item {
  id: root

  property var panel: null
  property string statusBin: Qt.resolvedUrl("bin/mailbox-bridge-status.js").toString().replace("file://", "")
  property string openBin: Qt.resolvedUrl("bin/mailbox-open-browser-extensions.js").toString().replace("file://", "")
  property string extensionPath: Qt.resolvedUrl("bridge-extension/source").toString().replace("file://", "")
  property string extensionFolder: Qt.resolvedUrl("bridge-extension").toString()
  property bool chromeOpened: false
  readonly property var accounts: root.panel && root.connected ? root.panel.accounts : []
  readonly property color softText: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.8)
  property bool developerMode: false
  property bool loaded: false
  property bool connected: false
  readonly property bool finished: root.loaded && root.accounts.length > 0
  readonly property int currentStep: !root.chromeOpened && !root.loaded ? 1 : !root.developerMode && !root.loaded ? 2 : !root.loaded ? 3 : !root.accounts.length ? 4 : 5

  function t(key) { return root.panel ? root.panel.t(key) : key }
  function show() {
    root.chromeOpened = false
    window.visible = true
    if (!statusProc.running) statusProc.running = true
  }
  function openChrome(page) {
    Quickshell.execDetached(["node", root.openBin, "--chrome", page])
    if (page === "extensions") { root.chromeOpened = true; ownTab.tries = 0; ownTab.ready = false; ownTab.restart() }
  }
  // Chrome refuses to open its Extensions page for another program, so the
  // helper opens a local page and copies the address. Once that very tab is in
  // front, type the address there; otherwise the page says which keys to press.
  function isOwnTab(toplevel) { return !!toplevel && /^google-chrome/i.test(toplevel.appId || "") && /^Mailbox → chrome:\/\/extensions(?: [-–—] Google Chrome)?$/.test(toplevel.title || "") }
  Timer {
    id: ownTab
    property int tries: 0
    property bool ready: false
    interval: 150
    repeat: true
    onTriggered: {
      if (!window.visible) { stop(); return }
      if (root.isOwnTab(ToplevelManager.activeToplevel)) {
        // First the address bar, then the address, looking again in between.
        if (ready) stop()
        Quickshell.execDetached(ready ? ["wtype", "chrome://extensions", "-k", "Return"] : ["wtype", "-M", "ctrl", "l", "-m", "ctrl"])
        ready = true
        return
      }
      if (ready) { stop(); return }
      tries++
      if (tries > 40) { stop(); return }
      var own = ToplevelManager.toplevels.values.find(root.isOwnTab)
      if (own) own.activate()
    }
  }

  Process {
    id: statusProc
    command: ["node", root.statusBin, "--chrome"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var status = JSON.parse(text)
          root.developerMode = status.developerMode === true
          root.loaded = status.upToDate === true
          root.connected = root.loaded && String(status.runtimeVersion || "").length > 0
        } catch (_) {}
      }
    }
  }
  // Chrome writes its profile state a few seconds after each change.
  Timer { interval: 2000; repeat: true; running: window.visible && !root.finished; onTriggered: { if (!statusProc.running) statusProc.running = true } }
  onFinishedChanged: { if (root.finished && root.panel) root.panel.checkBridgeStatus() }

  component StepCard: Rectangle {
    id: card
    property int number: 0
    property string title: ""
    property string detail: ""
    property bool done: false
    readonly property bool current: root.currentStep === number
    default property alias actions: actionFlow.data
    width: parent ? parent.width : 0
    height: cardColumn.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    color: card.current ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14) : "transparent"
    border.width: 1
    border.color: card.current ? Commons.Color.accent : Qt.rgba(Commons.Color.muted.r, Commons.Color.muted.g, Commons.Color.muted.b, 0.4)
    opacity: card.done || card.current ? 1 : 0.6
    Behavior on color { ColorAnimation { duration: Style.duration(160) } }

    Row {
      anchors.fill: parent
      anchors.margins: Style.space(10)
      spacing: Style.space(10)
      Rectangle {
        width: Style.space(26); height: width; radius: width / 2
        color: card.done ? Commons.Color.accent : "transparent"
        border.width: card.done ? 0 : 1
        border.color: card.current ? Commons.Color.accent : Commons.Color.muted
        Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: card.done ? "󰄬" : String(card.number); color: card.done ? Commons.Color.background : Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
      }
      Column {
        id: cardColumn
        width: parent.width - Style.space(36)
        spacing: Style.space(6)
        Text { textFormat: Text.PlainText; width: parent.width; text: card.title; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.body; font.bold: true; wrapMode: Text.WordWrap }
        Text { textFormat: Text.PlainText; width: parent.width; visible: text.length > 0; text: card.detail; color: root.softText; font.family: Style.font.family; font.pixelSize: Style.font.caption; wrapMode: Text.WordWrap }
        Flow { id: actionFlow; width: parent.width; spacing: Style.space(8); visible: children.length > 0 }
      }
    }
  }

  FloatingWindow {
    id: window
    visible: false
    title: "Mailbox · Google Chrome"
    // Opaque: themes may give popups an alpha that lets windows show through.
    color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 1)
    implicitWidth: 460
    implicitHeight: content.implicitHeight + 48
    minimumSize: Qt.size(400, 420)

    // The five steps are taller than a small screen.
    Flickable {
      id: scroller
      anchors.fill: parent
      contentWidth: width
      contentHeight: content.implicitHeight + 48
      interactive: contentHeight > height
      boundsBehavior: Flickable.StopAtBounds
      clip: true
      Column {
        id: content
        x: 24
        y: 24
        width: scroller.width - 48
        spacing: Style.space(12)

        // Header doubles as a grab handle: the window has no titlebar under
        // Hyprland, so pressing here hands the move to the compositor.
        Rectangle {
          id: header
          width: parent.width
          height: headerTitle.implicitHeight + Style.space(12)
          radius: Style.cornerRadius
          color: headerArea.containsMouse || headerArea.pressed ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.10) : "transparent"
          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
          Text { textFormat: Text.PlainText; id: headerTitle; anchors.left: parent.left; anchors.right: headerGrip.left; anchors.verticalCenter: parent.verticalCenter; text: "󰊯  " + root.t("Connect Google Chrome"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.heading; font.bold: true; elide: Text.ElideRight }
          Text { textFormat: Text.PlainText; id: headerGrip; anchors.right: parent.right; anchors.rightMargin: Style.space(4); anchors.verticalCenter: parent.verticalCenter; text: "󰇙󰇙"; color: Commons.Color.muted; opacity: headerArea.containsMouse ? 1 : 0.5; font.family: Style.font.family; font.pixelSize: Style.font.body }
          MouseArea {
            id: headerArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: window.startSystemMove()
          }
        }
        Text { textFormat: Text.PlainText; width: parent.width; text: root.t("Chrome only accepts this extension from its own Extensions page. No password is needed, and each step is ticked off when Chrome reports it."); color: root.softText; font.family: Style.font.family; font.pixelSize: Style.font.caption; wrapMode: Text.WordWrap }

        StepCard {
          number: 1
          title: root.t("Open Extensions in Chrome")
          detail: root.t("Mailbox takes you there. If the page does not change by itself, press the keys it shows.")
          done: root.chromeOpened || root.loaded
          Button { text: root.t("Open Chrome"); iconText: "󰊯"; bordered: true; onClicked: root.openChrome("extensions") }
        }
        StepCard {
          number: 2
          title: root.t("Turn on Developer mode")
          detail: root.t("It is the switch in the top-right corner of that page.")
          done: root.developerMode || root.loaded
        }
        StepCard {
          number: 3
          title: root.t("Drag Mailbox onto the page")
          detail: root.t("Drag this tile onto the Extensions page and drop it.")
          done: root.loaded

          Rectangle {
            id: dragTile
            width: Style.space(190); height: Style.space(40)
            radius: Style.cornerRadius
            color: tileArea.containsMouse ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.28) : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
            border.color: Commons.Color.accent
            Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "󰉋  Mailbox Local Bridge"; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
            // The visible tile stays put; this proxy carries the native drag.
            Item {
              id: dragProxy
              width: parent.width; height: parent.height
              Drag.dragType: Drag.Automatic
              Drag.supportedActions: Qt.CopyAction
              Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(root.extensionPath) + "\r\n" })
              Drag.active: tileArea.drag.active
            }
            MouseArea {
              id: tileArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
              drag.target: dragProxy
              preventStealing: true
              onPressed: dragTile.grabToImage(function(result) { dragProxy.Drag.imageSource = result.url })
              drag.onActiveChanged: { if (!drag.active) { dragProxy.x = 0; dragProxy.y = 0 } }
            }
          }
          Button { text: root.t("Show folder"); iconText: "󰉋"; bordered: false; tooltipText: "bridge-extension/source"; onClicked: Qt.openUrlExternally(root.extensionFolder) }
        }
        StepCard {
          number: 4
          title: root.t("Reload Gmail and HEY")
          detail: root.t("Open each Gmail account or the HEY Imbox so Mailbox can find it.")
          done: root.accounts.length > 0
          Button { text: "Gmail"; iconText: "󰊫"; bordered: true; onClicked: root.openChrome("gmail") }
          Button { text: "HEY"; iconText: "󰇮"; bordered: true; onClicked: root.openChrome("hey") }
        }
        // Last and optional. It is never ticked: the browser reports its own
        // permission, not whether each account has its notifications on.
        StepCard {
          number: 5
          visible: root.accounts.length > 0
          title: root.t("Turn on notifications in each account")
          detail: root.t("Gmail asks once per account: choose New mail notifications on and save. Your mail arrives without them, but they alert you right away.")
          Repeater {
            model: root.accounts
            Button {
              required property var modelData
              text: modelData.email
              iconText: modelData.provider === "hey" ? "󰇮" : "󰊫"
              bordered: true
              onClicked: root.panel.openAccountNotificationSettings(modelData)
            }
          }
        }

        Item {
          width: parent.width
          height: Style.space(36)
          Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; visible: root.finished; text: "󰄬  " + root.t("Chrome is connected."); color: Commons.Color.accent; font.family: Style.font.family; font.pixelSize: Style.font.body; font.bold: true }
          Button { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: root.t("Close"); bordered: root.finished; onClicked: window.visible = false }
        }
      }
    }
  }
}
