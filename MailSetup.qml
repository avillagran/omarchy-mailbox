import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Shown instead of an empty inbox while there is no mail source: first connect
// the browser, then open the mail once. The next step is always one button.
Item {
  id: setup
  required property var app
  readonly property bool connecting: !app.bridgeInstalled
  readonly property string suggested: app.bridgeBrowserTarget || app.bridgeDefaultBrowser
  readonly property var browsers: suggested ? [suggested] : ["chrome", "chromium", "brave"]

  function label(browser) { return browser === "chrome" ? app.t("Set up Chrome") : browser === "brave" ? app.t("Install in Brave") : app.t("Install in Chromium") }
  function connect(browser) { if (browser === "chrome") app.installBridge("chrome"); else app.installFlagsBridge(browser) }
  function next() {
    if (!setup.connecting) app.openInbox()
    else if (setup.suggested) setup.connect(setup.suggested)
    else app.showSettings()
  }

  Column {
    anchors.centerIn: parent
    width: Math.min(parent.width - Style.space(32), Style.space(440))
    spacing: Style.space(12)
    Text {
      textFormat: Text.PlainText
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      text: setup.connecting ? setup.app.t("Connect your browser") : setup.app.t("Open your mail once")
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.title
      font.bold: true
    }
    Text {
      textFormat: Text.PlainText
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      text: setup.connecting ? setup.app.t("Mailbox reads your mail from the browser where you are already signed in. It never asks for your password.")
        : setup.app.t("Open each Gmail account or the HEY Imbox so Mailbox can find it.")
      color: setup.app.softText
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(8)
      Repeater {
        model: setup.connecting ? setup.browsers : []
        Button {
          required property string modelData
          text: setup.label(modelData)
          bordered: true
          active: setup.browsers.length === 1
          enabled: !setup.app.bridgeBusy
          onClicked: setup.connect(modelData)
        }
      }
      Button { visible: !setup.connecting; text: setup.app.t("openGmail"); bordered: true; active: true; onClicked: setup.app.openInbox() }
      Button { visible: setup.connecting && setup.suggested.length > 0; text: setup.app.t("Other browser"); bordered: false; onClicked: setup.app.showSettings() }
    }
    Text {
      textFormat: Text.PlainText
      visible: text.length > 0
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      text: setup.app.bridgeInstallState || (setup.app.bridgeFlagsConfigured ? setup.app.bridgeStatusText : "")
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }
}
