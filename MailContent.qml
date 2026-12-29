import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Everything inside Mailbox, whatever holds it: the popup or the window. How
// many panes show depends on the chosen view and on the room there is.
PanelKeyCatcher {
  id: view
  required property var app
  property Component header
  property Component notices
  property Component accountFilters
  property Component preferences
  property bool windowed: false

  readonly property alias keyTarget: keyFront
  readonly property int panes: windowed ? (width >= Style.space(860) ? 3 : width >= Style.space(640) ? 2 : 1)
    : app.viewMode === "split" && width >= Style.space(700) ? 2 : 1
  readonly property bool readerShown: panes > 1 || app.readerOpen
  readonly property bool listShown: panes > 1 || !app.readerOpen
  readonly property bool setupShown: app.needsSetup && !app.settingsMode
  readonly property real preferencesHeight: top.implicitHeight + Style.space(8) + (settingsLoader.item ? settingsLoader.item.implicitHeight : 0)

  function focusKeys() { keyFront.forceActiveFocus() }
  function showSelected() { list.showSelected() }

  blocked: !!readerLoader.item && app.replyOpen && !keyFront.activeFocus
  onCloseRequested: {
    if (app.viewerOpen) app.closeViewer()
    else if (app.replyOpen && !app.settingsMode) app.closeReply()
    else if (app.settingsMode) app.showInbox()
    else if (panes === 1 && app.readerOpen) app.closeReader()
    else if (!windowed) app.close()
  }
  onMoveRequested: function(dx, dy) {
    if (viewerLoader.item) { if (dx) viewerLoader.item.step(dx); else viewerLoader.item.zoomBy(dy < 0 ? 1.5 : 1 / 1.5); return }
    if (app.settingsMode) { if (dx < 0) app.showInbox(); return }
    if (dy !== 0) app.moveEmail(dy)
    else if (panes === 1 && app.readerOpen) { if (dx < 0) app.closeReader() }
    else app.cycleAccount(dx)
  }
  onReturnRequested: { if (app.viewerOpen) return; if (setupShown) { setupLoader.item?.next(); return } if (!app.settingsMode) { app.returnTriggered = true; app.openSelectedEmail(); Qt.callLater(function() { app.returnTriggered = false }) } }
  onActivateRequested: {
    if (app.settingsMode || app.returnTriggered || app.viewerOpen) return
    if (readerShown && readerLoader.item) readerLoader.item.page(1)
    else app.readEmail(app.selectedEmailIndex)
  }
  onTabRequested: function(direction) { if (!app.settingsMode && !app.viewerOpen) app.cycleAccount(direction) }
  onTextKey: function(text) {
    if (app.settingsMode && (text.toLowerCase() === "i" || text.toLowerCase() === "h")) app.showInbox()
    else if (!app.settingsMode && text === ",") app.showSettings()
  }

  // Focused child: sees keys before the shared catcher, which ignores
  // modifiers and has no paging keys.
  Item {
    id: keyFront
    focus: true
    Keys.onPressed: function(event) {
      if (view.app.settingsMode) return
      if (viewerLoader.item) {
        if (event.text === "+" || event.text === "=") viewerLoader.item.zoomBy(1.5)
        else if (event.text === "-") viewerLoader.item.zoomBy(1 / 1.5)
        else if (event.text === "0") viewerLoader.item.zoom = 1
        else return
        event.accepted = true
        return
      }
      var reader = view.readerShown ? readerLoader.item : null
      var plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
      if (event.key === Qt.Key_Space && (event.modifiers & Qt.ShiftModifier)) { if (reader) reader.page(-1); event.accepted = true }
      else if (reader && event.key === Qt.Key_PageDown) { reader.page(1); event.accepted = true }
      else if (reader && event.key === Qt.Key_PageUp) { reader.page(-1); event.accepted = true }
      else if (reader && event.key === Qt.Key_Home) { reader.edge(false); event.accepted = true }
      else if (reader && event.key === Qt.Key_End) { reader.edge(true); event.accepted = true }
      else if (reader && event.key === Qt.Key_C && (event.modifiers & Qt.ControlModifier)) event.accepted = reader.copySelection()
      else if (plain && (event.text === "r" || event.text === "R")) { view.app.openReply(); event.accepted = true }
      else if (plain && (event.text === "v" || event.text === "V")) { view.app.cycleView(); event.accepted = true }
    }
  }

  Column {
    id: top
    anchors { top: parent.top; left: parent.left; right: parent.right }
    spacing: Style.space(8)
    Loader { width: parent.width; sourceComponent: view.header }
    PanelSeparator { foreground: Commons.Color.popups.text }
    Loader { width: parent.width; active: !view.app.settingsMode; visible: active && !!item && item.implicitHeight > 0; sourceComponent: view.notices }
  }

  Flickable {
    id: settingsScroll
    visible: view.app.settingsMode
    anchors { top: top.bottom; topMargin: Style.space(8); left: parent.left; right: parent.right; bottom: parent.bottom }
    contentWidth: width
    contentHeight: settingsLoader.item ? settingsLoader.item.implicitHeight : 0
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    Loader { id: settingsLoader; width: Math.min(settingsScroll.width, Style.space(720)); active: view.app.settingsMode; sourceComponent: view.preferences }
  }

  Item {
    id: mail
    visible: !view.app.settingsMode && !view.setupShown
    anchors { top: top.bottom; topMargin: Style.space(8); left: parent.left; right: parent.right; bottom: hints.top; bottomMargin: Style.space(8) }

    Loader {
      id: side
      active: view.panes === 3
      visible: active
      anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
      width: active ? Style.space(170) : 0
      sourceComponent: MailSidebar { app: view.app }
    }
    Rectangle { id: sideLine; visible: side.active; anchors { left: side.right; leftMargin: Style.space(8); top: parent.top; bottom: parent.bottom } width: 1; color: view.app.lineColor }

    Item {
      id: listPane
      visible: view.listShown
      anchors { left: side.active ? sideLine.right : parent.left; leftMargin: side.active ? Style.space(8) : 0; top: parent.top; bottom: parent.bottom }
      width: view.panes > 1 ? Style.space(300) : parent.width
      Loader { id: filters; active: view.panes < 3; visible: active; width: parent.width; height: active ? Style.space(32) : 0; sourceComponent: view.accountFilters }
      MailList {
        id: list
        app: view.app
        anchors { top: filters.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
      }
      Button {
        visible: view.app.listedEmails.length === 0
        anchors.centerIn: parent
        text: view.app.fetchStatus === "login-required" ? view.app.t("openGmail") : view.app.t("openInbox")
        bordered: true
        onClicked: view.app.openInbox()
      }
    }
    Rectangle { id: listLine; visible: view.panes > 1; anchors { left: listPane.right; leftMargin: Style.space(8); top: parent.top; bottom: parent.bottom } width: 1; color: view.app.lineColor }

    Loader {
      id: readerLoader
      active: view.readerShown && !view.app.settingsMode
      visible: active
      anchors { left: view.panes > 1 ? listLine.right : parent.left; leftMargin: view.panes > 1 ? Style.space(14) : 0; right: parent.right; top: parent.top; bottom: parent.bottom }
      sourceComponent: MailReader { app: view.app; standalone: view.panes === 1 }
    }
  }

  Loader {
    id: setupLoader
    anchors { top: top.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
    active: view.setupShown && view.app.bridgeStatusKnown || view.setupShown && view.app.bridgeInstallState.length > 0
    visible: active
    sourceComponent: MailWelcome { app: view.app }
  }

  Loader {
    id: viewerLoader
    z: 1
    anchors.fill: parent
    active: view.app.viewerOpen && !view.app.settingsMode
    visible: active
    sourceComponent: ImageViewer { app: view.app }
  }

  Row {
    id: hints
    visible: !view.app.settingsMode && !view.setupShown
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
    spacing: Style.space(16)
    clip: true
    readonly property string provider: view.app.currentEmail && view.app.currentEmail.provider === "hey" ? "HEY" : "Gmail"
    Repeater {
      model: view.app.replyOpen ? [["Ctrl ↵", hints.provider === "HEY" ? view.app.t("Reply in HEY") : view.app.t("Reply in Gmail")], ["Esc", view.app.t("Close")]]
        : [["↑↓", view.app.t("Message")]]
          .concat(view.panes === 1 && view.app.readerOpen ? [["←", view.app.t("List")]] : [["←→", view.app.t("Account")]])
          .concat(view.readerShown ? [] : [["Space", view.app.t("Read")]])
          .concat([["R", view.app.t("Reply")], ["V", view.app.t("View")], ["↵", view.app.tf("Open in %1", [hints.provider])]])
      Row {
        required property var modelData
        spacing: Style.space(5)
        Text { textFormat: Text.PlainText; text: modelData[0]; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; font.bold: true }
        Text { textFormat: Text.PlainText; text: modelData[1]; color: view.app.softText; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall }
      }
    }
  }
}
