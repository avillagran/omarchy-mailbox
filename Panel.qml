// Mailbox Panel — Gmail and HEY unread Inbox popup.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

Panel {
  id: root
  moduleName: "io.github.avillagran.omarchy-mailbox"
  ipcTarget: "io.github.avillagran.omarchy-mailbox"
  manageIpc: false

  property var emails: []
  property var accounts: []
  property var removedAccounts: []
  property var accountToRemove: null
  property string accountAction: "remove-account"
  property string accountActionState: ""
  property var sourceInfo: ({})
  property int totalUnread: 0
  property string fetchStatus: "loading"
  property string fetchMessage: ""
  property bool syncing: false
  property var themePalette: ({})
  FileView {
    id: panelThemeColors
    path: Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadThemePalette(text())
    onFileChanged: reload()
  }
  Connections {
    target: Commons.Color
    function onShellValuesChanged() { panelThemeColors.reload() }
  }
  property string binPath: Qt.resolvedUrl("bin/mailbox.js").toString().replace("file://", "")
  property string settingsBin: Qt.resolvedUrl("bin/mailbox-settings.js").toString().replace("file://", "")
  property string bridgeRegisterBin: Qt.resolvedUrl("bin/mailbox-bridge-register.js").toString().replace("file://", "")
  property string bridgeExtensionPath: Qt.resolvedUrl("bridge-extension/source").toString().replace("file://", "")
  property string draftsBin: Qt.resolvedUrl("bin/mailbox-drafts.js").toString().replace("file://", "")
  // Reply composer. Text is saved to a local draft while typing and handed to
  // the browser extension, which fills the reply in the account; Send stays there.
  property bool replyOpen: false
  property var replyEmail: null
  property string replyState: ""
  property bool replyDirty: false
  // Threads with a saved reply draft, keyed by account and thread id.
  property var draftKeys: ({})
  property string forceRefreshBin: Qt.resolvedUrl("bin/mailbox-force-refresh.js").toString().replace("file://", "")
  property string bridgeInstallState: ""
  property string bridgeStatusText: ""
  property bool bridgeUpToDate: false
  property bool bridgeInstalled: false
  property bool bridgeLegacyRegistration: false
  property bool bridgeBrowserAutomatic: false
  property string bridgeBrowserTarget: ""
  property bool bridgeBrowserTargetChosen: false
  property string pendingBrowserTargetSave: ""
  property bool bridgeFlagsConfigured: false
  property bool bridgeStatusKnown: false
  property string bridgeStatusBin: Qt.resolvedUrl("bin/mailbox-bridge-status.js").toString().replace("file://", "")
  property string keybindBin: Qt.resolvedUrl("bin/mailbox-keybind.js").toString().replace("file://", "")
  property string shortcutKey: "Q"
  property string shortcutState: ""
  property int maxMessagesPerAccount: 50
  property bool downloadBodies: true
  property string bodySettingsState: ""
  property var i18nCatalog: ({})
  property string language: "en"
  property var msgids: ({})
  property var pendingBadgeSave: null
  property var activeBadgeSave: null
  property string bridgePendingBin: Qt.resolvedUrl("bin/mailbox-bridge-pending.js").toString().replace("file://", "")
  property bool settingsMode: false
  property string selectedAccount: "__all__"
  property int selectedEmailIndex: 0
  property int expandedEmailIndex: -1
  // Space opens the selected message and keeps reading mode on while moving;
  // Shift+Space opens every message at once.
  property bool readingMode: false
  property bool expandAll: false
  // Inbox 0 lists only messages not yet seen; the list empties as you read.
  property bool inboxZero: false
  // The browser extension block stays folded while everything is healthy and
  // opens by itself whenever an install or update needs attention.
  property bool bridgeSectionExpanded: false
  // Installed but not current (older running copy, disabled, missing host).
  // Kept from the last finished check so the bar badge does not flicker.
  property bool bridgeNeedsUpdate: false
  readonly property bool bridgeSectionOpen: !root.bridgeStatusKnown || !root.bridgeUpToDate || root.bridgeSectionExpanded
  property bool returnTriggered: false
  function selectedEmail() { var rows = root.filteredEmails(); return rows.length && root.selectedEmailIndex >= 0 ? rows[root.selectedEmailIndex] : null }
  function t(key) { var msgid = root.msgids[key] || key; var selected = root.i18nCatalog[root.language] || {}; return selected[msgid] !== undefined ? selected[msgid] : msgid }
  property real nowMs: Date.now()
  // Inbox UIs label recent mail with a bare clock time relative to the moment
  // of capture. Derive the label from the resolved timestamp so an old snapshot
  // never reads as today's mail.
  function displayDate(email) {
    var stamp = Number(email && email.dateSort || 0)
    if (!(stamp > 0)) return email && email.date ? String(email.date) : ""
    var when = new Date(stamp), now = new Date(root.nowMs), locale = Qt.locale(root.language)
    if (when.toDateString() === now.toDateString()) return when.toLocaleTimeString(locale, Locale.ShortFormat)
    return when.toLocaleDateString(locale, when.getFullYear() === now.getFullYear() ? "d MMM" : "d MMM yyyy")
  }
  // A missing extension leaves only the saved copy. Say so, with its age,
  // instead of presenting it as a live Inbox.
  function staleNotice() {
    if (!root.bridgeStatusKnown || root.bridgeInstalled) return ""
    var last = 0
    for (var i = 0; i < root.accounts.length; i++) last = Math.max(last, Number(root.accounts[i].lastCapturedAt || 0))
    return last > 0 ? root.t("Extension not installed") + " · 󰑐 " + root.displayDate({ dateSort: last }) : ""
  }
  function receptionDetail(account) {
    var messages = {
      "ok": "Background reception verified.",
      "signed-out": "Background reception needs sign-in or was denied by Gmail.",
      "account-mismatch": "Gmail returned a different account. Reception is blocked.",
      "network-error": "Background reception failed: network error.",
      "timeout": "Background reception failed: request timed out.",
      "unavailable": "Gmail's background feed is unavailable for this account.",
      "too-large": "Gmail's background feed exceeded the size limit.",
      "invalid-feed": "Gmail's background response could not be verified.",
      "stale": "Background reception stopped responding.",
      "unverified": "Background reception has not been verified."
    }
    var detail = root.t(messages[account.receptionState] || messages.unverified)
    if (account.receptionCheckedAt > 0) detail += " · " + root.t("Last check") + ": " + new Date(account.receptionCheckedAt).toLocaleTimeString(Qt.locale(root.language), Locale.ShortFormat)
    return detail
  }
  function receptionWarnings() {
    return root.accounts.filter(function(account) { return !account.notificationHealthy }).map(function(account) {
      return account.initials + ": " + root.receptionDetail(account)
    }).join("\n")
  }
  function hasDraft(email) { return !!email && !!email.threadId && root.draftKeys[(email.account || "") + "\u0000" + email.threadId] === true }
  function refreshDrafts() { if (!draftListProc.running) draftListProc.running = true }
  function browserFlag() { return root.bridgeBrowserTarget === "chromium" ? "--chromium" : root.bridgeBrowserTarget === "brave" ? "--brave" : root.bridgeBrowserTarget === "chrome" ? "--chrome" : "" }
  function replyRequest(extra) {
    var email = root.replyEmail || {}
    var request = { account: email.account || "", threadId: email.threadId || "", index: email.index || root.gmailIndex(root.accountFor(email.account) || {}), provider: email.provider || "gmail", url: email.url || "", from: email.from || "", subject: email.subject || "" }
    for (var key in extra) request[key] = extra[key]
    return JSON.stringify(request) + "\n"
  }
  function openReply() {
    var email = root.selectedEmail()
    if (!email || email.notification || !email.threadId) return
    root.replyGeneration++
    root.replyEmail = email
    root.replyState = ""
    root.replyDirty = false
    replyEditor.text = ""
    replyEditor.resetHistory()
    root.replyOpen = true
    draftLoadProc.running = true
    Qt.callLater(function() { replyEditor.forceActiveFocus() })
  }
  property int replyGeneration: 0
  property var pasteContext: null
  function pasteReply() {
    if (!root.replyOpen || pasteReplyProc.running) return
    root.pasteContext = { generation: root.replyGeneration, text: replyEditor.text, start: replyEditor.selectionStart, end: replyEditor.selectionEnd }
    pasteReplyProc.running = true
  }
  Process {
    id: pasteReplyProc
    command: ["node", Qt.resolvedUrl("bin/mailbox-paste.js").toString().replace("file://", "")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var context = root.pasteContext
        if (!context || !root.replyOpen || context.generation !== root.replyGeneration || context.text !== replyEditor.text) return
        try {
          var value = JSON.parse(text)
          if (typeof value.text !== "string") return
          replyEditor.select(context.start, context.end)
          replyEditor.replaceSelection(value.text)
        } catch (_) {}
      }
    }
  }
  function saveReplyNow() { if (!root.replyOpen || !root.replyDirty) return; if (draftSaveProc.running) { draftSaveTimer.restart(); return } root.replyDirty = false; root.replyState = root.t("Saving draft…"); draftSaveProc.running = true }
  function closeReply() { root.replyGeneration++; root.saveReplyNow(); root.replyOpen = false; Qt.callLater(function() { keyFront.forceActiveFocus() }) }
  function sendReplyToBrowser() { if (!root.replyOpen || draftOpenProc.running) return; root.replyDirty = false; root.replyState = root.t("Opening the reply…"); draftOpenProc.command = ["node", root.draftsBin, "open"].concat(root.browserFlag() ? [root.browserFlag()] : []); draftOpenProc.running = true }
  function discardReply() { root.replyGeneration++; draftDiscardProc.running = true; root.replyDirty = false; replyEditor.text = ""; root.replyOpen = false; Qt.callLater(function() { keyFront.forceActiveFocus() }) }
  function tf(key, values) { var result = root.t(key); for (var i = 0; i < values.length; i++) result = result.replace("%" + (i + 1), values[i]); return result }
  function isExpanded(index, email) { return !!email && !email.notification && (root.expandAll || root.expandedEmailIndex === index) }
  function moveEmail(delta) {
    var rows = root.filteredEmails(); if (!rows.length) return
    root.selectedEmailIndex = Math.max(0, Math.min(rows.length - 1, root.selectedEmailIndex + delta))
    if (root.readingMode) root.expandedEmailIndex = root.selectedEmailIndex
    Qt.callLater(root.ensureSelectedEmailVisible)
  }
  function toggleSelectedEmail() {
    var email = root.selectedEmail(); if (!email || email.notification) return
    var open = root.expandedEmailIndex === root.selectedEmailIndex && root.readingMode
    root.readingMode = !open
    root.expandedEmailIndex = open ? -1 : root.selectedEmailIndex
    Qt.callLater(root.ensureSelectedEmailVisible)
  }
  function toggleAllEmails() {
    root.expandAll = !root.expandAll
    root.readingMode = false
    root.expandedEmailIndex = -1
    Qt.callLater(root.ensureSelectedEmailVisible)
  }
  function openSelectedEmail() { var email = root.selectedEmail(); if (email) root.openEmail(email) }
  function selectedUnread() {
    if (root.selectedAccount === "__all__") return root.totalUnread
    for (var i = 0; i < root.accounts.length; i++) if (root.accounts[i].email === root.selectedAccount) return root.accounts[i].unread
    return 0
  }
  function filteredEmails() {
    return root.emails.filter(function(email) {
      if (root.selectedAccount !== "__all__" && email.account !== root.selectedAccount) return false
      return !root.inboxZero || !email.read
    })
  }
  // Bound once per change so row delegates do not re-filter the whole list.
  readonly property var listedEmails: root.filteredEmails()
  function dayKey(email) {
    var stamp = Number(email && email.dateSort || 0)
    if (!(stamp > 0)) return ""
    var when = new Date(stamp)
    return when.getFullYear() + "-" + when.getMonth() + "-" + when.getDate()
  }
  // "Today", "Yesterday", or the locale's long date (weekday, day and month;
  // the year only when it is not the current one), in the local time zone.
  function dayLabel(email) {
    var stamp = Number(email && email.dateSort || 0)
    if (!(stamp > 0)) return ""
    var when = new Date(stamp), now = new Date(root.nowMs)
    var yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1)
    if (when.toDateString() === now.toDateString()) return root.t("Today")
    if (when.toDateString() === yesterday.toDateString()) return root.t("Yesterday")
    var locale = Qt.locale(root.language)
    var format = locale.dateFormat(Locale.LongFormat)
    if (when.getFullYear() === now.getFullYear())
      format = format.replace(/,?\s*(?:'[^']*'\s*)?y+\s*(?:'[^']*'\.?|г\.|年|년)?\s*/g, " ").replace(/[\s,]+$/, "").trim()
    var text = when.toLocaleDateString(locale, format)
    return text.charAt(0).toUpperCase() + text.slice(1)
  }
  function toggleInboxZero() {
    root.inboxZero = !root.inboxZero
    Quickshell.execDetached(["node", root.settingsBin, "set-inbox-zero", root.inboxZero ? "true" : "false"])
    root.selectedEmailIndex = 0
    root.expandedEmailIndex = root.readingMode ? 0 : -1
    Qt.callLater(root.ensureSelectedEmailVisible)
  }
  function ensureSelectedEmailVisible() {
    var rows = root.filteredEmails()
    if (!rows.length) { root.selectedEmailIndex = 0; return }
    root.selectedEmailIndex = Math.max(0, Math.min(rows.length - 1, root.selectedEmailIndex))
    var item = emailRepeater.itemAt(root.selectedEmailIndex)
    if (!item || !item.visible) return
    var top = item.y
    var bottom = top + item.height
    var target = scroll.contentY
    if (top < target) target = top
    else if (bottom > target + scroll.height) target = bottom - scroll.height
    scroll.contentY = Math.max(0, Math.min(target, Math.max(0, scroll.contentHeight - scroll.height)))
  }
  function emailBodyText(email) {
    var parts = email && email.body && email.body.messages ? email.body.messages : []
    var content = []
    for (var i = 0; i < parts.length; i++) if (parts[i].text) content.push((parts[i].from ? parts[i].from + (parts[i].date ? " · " + parts[i].date : "") + "\n" : "") + parts[i].text)
    if (content.length) return content.join("\n\n────────────────\n\n")
    if (email && email.bodyState === "too-large") return root.t("bodyTooLarge")
    return String(email && email.snippet || "") + "\n\n" + root.t("bodyNotCached")
  }
  function accountFor(email) {
    for (var i = 0; i < root.accounts.length; i++) if (root.accounts[i].email === email) return root.accounts[i]
    return null
  }
  // These are injected by BarWidget after the bar is assigned asynchronously.
  // Without them KeyboardPanel cannot anchor its layer-shell surface.
  property var bar: null
  property var anchorItem: null
  property var hostWidget: null
  // The bar coordinates popouts by its BarWidget instance, never this nested
  // panel. Using the panel creates stale ownership and intermittent mapping.
  readonly property var barIdentity: hostWidget || root

  Timer {
    id: pollTimer
    interval: 300000
    repeat: true
    running: root.opened
    onTriggered: root.refresh()
  }

  Timer { interval: 60000; repeat: true; running: root.opened; triggeredOnStart: true; onTriggered: root.nowMs = Date.now() }

  Process {
    id: fetchProc
    command: ["node", root.binPath]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseResult(text)
    }
  }

  Process {
    id: bridgeInstallProc
    command: ["node", root.bridgeRegisterBin]
    running: false
    onExited: function(exitCode) {
      if (exitCode === 0) root.openBrowserExtensionSetup()
      bridgeStatusRetry.restart()
    }
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { if (text.trim().length) root.bridgeInstallState = root.tf("installFailed", [text.trim()]) }
    }
  }
  Process {
    id: flagsBridgeInstallProc
    command: ["node", root.bridgeRegisterBin, root.bridgeBrowserTarget === "brave" ? "--brave" : "--chromium"]
    running: false
    onExited: function(exitCode) { if (exitCode === 0) root.bridgeInstallState = root.tf("Quit and reopen %1 to activate Mailbox Local Bridge.", [root.browserDisplayName(root.bridgeBrowserTarget)]); bridgeStatusRetry.restart() }
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { if (text.trim().length) root.bridgeInstallState = root.tf("installFailed", [text.trim()]) }
    }
  }


  Process {
    id: bridgeStatusProc
    command: root.bridgeBrowserTarget === "chromium" ? ["node", root.bridgeStatusBin, "--chromium"]
      : root.bridgeBrowserTarget === "brave" ? ["node", root.bridgeStatusBin, "--brave"]
      : root.bridgeBrowserTarget === "chrome" ? ["node", root.bridgeStatusBin, "--chrome"]
      : ["node", root.bridgeStatusBin]
    running: false
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: function() { try {
      var status = JSON.parse(text)
      // Ignore a status request launched for a browser the user has since changed.
      if (root.bridgeBrowserTarget && (root.bridgeBrowserTarget === "chromium" ? !/chromium/i.test(status.browser || "")
          : root.bridgeBrowserTarget === "brave" ? !/brave/i.test(status.browser || "")
          : !/chrome/i.test(status.browser || ""))) {
        root.bridgeStatusKnown = false
        bridgeStatusRetry.restart()
        return
      }
      // The desktop default can be Chrome while Mailbox is installed in Chromium.
      // Recheck Chromium instead of reporting its working installation as absent.
      if (!root.bridgeBrowserTarget && !root.bridgeBrowserAutomatic && status.flagsConfigured && !status.installed) {
        if (!status.legacyRegistration) {
          root.bridgeBrowserTarget = /brave/i.test(status.browser || "") ? "brave" : "chromium"
          root.bridgeFlagsConfigured = true
          root.bridgeStatusKnown = false
          root.bridgeStatusText = root.t("checkingExtension")
          bridgeStatusRetry.restart()
          return
        }
      }
      root.bridgeInstalled = status.installed === true
      root.bridgeNeedsUpdate = status.installed === true && status.upToDate !== true
      root.bridgeLegacyRegistration = status.legacyRegistration === true
      root.bridgeBrowserAutomatic = status.automatic === true
      root.bridgeFlagsConfigured = status.flagsConfigured === true
      root.bridgeUpToDate = status.upToDate === true
      root.bridgeStatusKnown = true
      root.bridgeStatusText = status.legacyRegistration ? root.t("A legacy system browser registration remains. Ask an administrator to remove it before loading the unpacked extension.")
        : status.removalReady ? (root.bridgeBrowserAutomatic ? root.tf("Quit and reopen %1 to complete removal.", [root.browserDisplayName(root.bridgeBrowserTarget)]) : root.t("Remove Mailbox Local Bridge in chrome://extensions to finish uninstalling."))
        : root.bridgeUpToDate ? root.tf("Extension %1 is configured; confirm it in the browser.", [status.loadedVersion])
        : root.bridgeBrowserAutomatic && root.bridgeFlagsConfigured ? root.tf("Quit and reopen %1 to activate Mailbox Local Bridge.", [root.browserDisplayName(root.bridgeBrowserTarget)])
        : status.installed ? root.t("Enable or reload Mailbox Local Bridge in chrome://extensions.") : root.t("extensionNotInstalled")
    } catch (_) { root.bridgeInstalled = false; root.bridgeFlagsConfigured = false; root.bridgeLegacyRegistration = false; root.bridgeUpToDate = false; root.bridgeStatusKnown = true; root.bridgeStatusText = root.t("extensionCheckFailed") } } }
  }

  // Drafts go over stdin, never argv.
  Process {
    id: draftListProc
    command: ["node", root.draftsBin, "list"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var keys = {}
          var drafts = JSON.parse(text).drafts || []
          for (var i = 0; i < drafts.length; i++) keys[drafts[i].account + "\u0000" + drafts[i].threadId] = true
          root.draftKeys = keys
        } catch (_) {}
      }
    }
  }
  Process {
    id: draftLoadProc
    command: ["node", root.draftsBin, "load"]
    stdinEnabled: true
    onStarted: write(root.replyRequest({}))
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var draft = JSON.parse(text)
          if (draft.text && replyEditor.text.length === 0) { replyEditor.text = draft.text; replyEditor.resetHistory(); root.replyDirty = false; root.replyState = root.tf("Draft saved %1", [root.displayDate({ dateSort: draft.savedAt })]) }
        } catch (_) {}
      }
    }
  }
  Process {
    id: draftSaveProc
    command: ["node", root.draftsBin, "save"]
    stdinEnabled: true
    onStarted: write(root.replyRequest({ text: replyEditor.text }))
    onExited: function(exitCode) { root.replyState = exitCode === 0 ? root.tf("Draft saved %1", [root.displayDate({ dateSort: Date.now() })]) : root.t("Could not save the draft."); root.refreshDrafts() }
  }
  Timer { id: draftSaveTimer; interval: 700; repeat: false; onTriggered: root.saveReplyNow() }
  Process {
    id: draftOpenProc
    command: ["node", root.draftsBin, "open"]
    stdinEnabled: true
    onStarted: write(root.replyRequest({ text: replyEditor.text }))
    onExited: function(exitCode) { root.refreshDrafts(); if (exitCode === 0) { root.replyState = root.t("Reply opened in your browser. Review it and press Send there."); root.replyOpen = false; root.close() } }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: { if (text.trim().length) root.replyState = root.tf("Could not open the reply: %1", [text.trim()]) } }
  }
  Process {
    id: draftDiscardProc
    command: ["node", root.draftsBin, "discard"]
    stdinEnabled: true
    onStarted: write(root.replyRequest({}))
    onExited: root.refreshDrafts()
  }

  Timer { interval: 120000; repeat: true; running: true; triggeredOnStart: true; onTriggered: { if (!bridgeStatusProc.running) bridgeStatusProc.running = true } }
  Timer { id: bridgeStatusRetry; interval: 3500; repeat: false; onTriggered: { if (!bridgeStatusProc.running) bridgeStatusProc.running = true } }

  property string pendingAccountEmail: ""
  Process {
    id: pendingAccountProc
    // The account address goes over stdin, never in process arguments.
    command: ["node", root.bridgePendingBin]
    stdinEnabled: true
    onStarted: write(JSON.stringify({ email: root.pendingAccountEmail }) + "\n")
  }
  Process {
    id: badgeSaveProc
    running: false
    // The account address goes over stdin, never in process arguments.
    command: ["node", root.settingsBin, "set"]
    stdinEnabled: true
    onStarted: write(JSON.stringify({ email: root.activeBadgeSave.email, initials: root.activeBadgeSave.initials, color: root.activeBadgeSave.color }) + "\n")
    onExited: function() { root.finishBadgeSave() }
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: function() { if (text.trim().length) console.warn("Mailbox badge save failed: " + text.trim()) } }
  }
  Process {
    id: accountActionProc
    command: root.accountAction === "restore-accounts" ? ["node", root.settingsBin, "restore-accounts"] : ["node", root.settingsBin, "remove-account"]
    running: false
    stdinEnabled: true
    onStarted: { write(JSON.stringify({ email: root.accountToRemove ? root.accountToRemove.email : "" }) + "\n"); stdinEnabled = false }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: { try { root.removedAccounts = JSON.parse(text).removedAccounts || [] } catch (_) {} } }
    onExited: function(exitCode) {
      root.accountActionState = exitCode === 0 ? "" : root.t("Could not update accounts.")
      if (exitCode === 0) {
        if (root.accountToRemove && root.selectedAccount === root.accountToRemove.email) root.selectedAccount = "__all__"
        root.accountToRemove = null
        if (root.hostWidget) root.hostWidget.refresh(true)
        shortcutLoadProc.running = true
      }
    }
  }

  Process {
    id: bridgeUninstallProc
    command: ["node", root.bridgeRegisterBin, "--remove"]
    running: false
    onExited: function(exitCode) { if (exitCode === 0) root.bridgeInstallState = root.bridgeBrowserAutomatic ? root.tf("Quit and reopen %1 to complete removal.", [root.browserDisplayName(root.bridgeBrowserTarget)]) : root.t("Remove Mailbox Local Bridge in chrome://extensions to finish uninstalling."); bridgeStatusRetry.restart() }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: function() { if (text.trim().length) root.bridgeInstallState = root.tf("uninstallFailed", [text.trim()]) } }
  }

  Process {
    id: browserTargetSaveProc
    command: ["node", root.settingsBin, "set-browser", root.bridgeBrowserTarget]
    running: false
    onExited: function(exitCode) {
      if (exitCode !== 0) console.warn("Mailbox browser selection could not be saved")
      if (root.pendingBrowserTargetSave) {
        var pending = root.pendingBrowserTargetSave
        root.pendingBrowserTargetSave = ""
        root.saveBrowserTarget(pending)
      }
    }
    stdout: StdioCollector { waitForEnd: true }
  }
  Process {
    id: shortcutLoadProc
    command: ["node", root.settingsBin, "get"]
    running: false
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: function() { try {
      var value = JSON.parse(text)
      root.removedAccounts = value.removedAccounts || []
      root.shortcutKey = value.shortcutKey || "Q"
      root.maxMessagesPerAccount = value.maxMessagesPerAccount || 50
      root.downloadBodies = value.downloadBodies !== false
      root.inboxZero = value.inboxZero === true
      if (!root.bridgeBrowserTargetChosen) {
        var selected = value.bridgeBrowserTarget || ""
        if (root.bridgeBrowserTarget !== selected) {
          root.bridgeBrowserTarget = selected
          root.bridgeBrowserAutomatic = selected === "chromium" || selected === "brave"
          bridgeStatusRetry.restart()
        }
      }
    } catch (_) {} } }
  }

  Process {
    id: bodySettingsProc
    running: false
    onExited: function(exitCode) { root.bodySettingsState = exitCode === 0 ? root.t("saved") : root.t("settingsSaveFailed"); if (root.hostWidget) root.hostWidget.refresh(false) }
  }

  Process {
    id: shortcutSaveProc
    running: false
    onExited: function(exitCode) { if (exitCode === 0) { keybindProc.command = ["node", root.keybindBin, root.shortcutKey]; keybindProc.running = true } else root.shortcutState = root.t("shortcutSaveFailed") }
  }

  Process {
    id: keybindProc
    running: false
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: function() { root.shortcutState = root.tf("shortcutSaved", [root.shortcutKey]) } }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: function() { if (text.trim().length) root.shortcutState = root.tf("shortcutFailed", [text.trim()]) } }
  }

  function parseResult(text) {
    try {
      var data = JSON.parse(text)
      root.emails = data.emails || []
      root.accounts = data.accounts || root.accounts
      root.sourceInfo = data.source || root.sourceInfo
      root.totalUnread = data.total || 0
      root.fetchStatus = data.status || "ok"
      root.fetchMessage = data.message || ""
      root.selectedEmailIndex = Math.max(0, Math.min(root.selectedEmailIndex, Math.max(0, root.filteredEmails().length - 1)))
      Qt.callLater(root.ensureSelectedEmailVisible)
    } catch (e) {
      root.emails = []
      root.totalUnread = 0
      root.fetchStatus = "unavailable"
      root.fetchMessage = root.t("invalidResponse")
    }
  }

  function refresh(forceExtensionCapture) {
    root.syncing = true
    if (forceExtensionCapture === true && root.settingsMode) {
      if (root.bridgeUpToDate) {
        Quickshell.execDetached(root.bridgeBrowserTarget === "chromium" ? ["node", root.forceRefreshBin, "--chromium"]
          : root.bridgeBrowserTarget === "brave" ? ["node", root.forceRefreshBin, "--brave"]
          : root.bridgeBrowserTarget === "chrome" ? ["node", root.forceRefreshBin, "--chrome"]
          : ["node", root.forceRefreshBin])
      } else {
        root.bridgeInstallState = root.t("extensionNotInstalled")
        root.checkBridgeStatus()
      }
    }
    if (root.hostWidget) root.hostWidget.refresh(true)
  }
  function openAccountInbox(account) {
    if (!account) return
    if (root.safeInboxUrl(account)) { Quickshell.execDetached(["xdg-open", root.safeInboxUrl(account)]); return }
    root.pendingAccountEmail = String(account.email || "")
    if (!pendingAccountProc.running) pendingAccountProc.running = true
    var slot = String(account.index === undefined || account.index === null ? "" : account.index)
    var target = /^[0-9]{1,3}$/.test(slot) ? "https://mail.google.com/mail/u/" + slot + "/#inbox" : "https://mail.google.com/mail/#inbox"
    Quickshell.execDetached(["xdg-open", target])
  }
  function openAccountNotificationSettings(account) {
    if (!account) return
    var target = account.provider === "gmail"
      ? "https://mail.google.com/mail/u/" + root.gmailIndex(account) + "/#settings/general"
      : (root.safeInboxUrl(account) || "https://app.hey.com/")
    Quickshell.execDetached(["xdg-open", target])
  }
  function openInbox() {
    var account = root.accountFor(root.selectedAccount)
    if (account && account.unavailable) {
      root.openAccountInbox(account)
      return
    }
    if (root.safeInboxUrl(account)) { Quickshell.execDetached(["xdg-open", root.safeInboxUrl(account)]); return }
    Quickshell.execDetached(["xdg-open", "https://mail.google.com/mail/u/" + root.gmailIndex(account) + "/#inbox"])
  }
  // Checked again right before launch, not only when the bridge cache was parsed.
  function safeInboxUrl(account) {
    var url = String(account && account.inboxUrl || "")
    return /^https:\/\/mail\.google\.com\/mail\/u\/[0-9]{1,3}\/(?:#inbox)?$/.test(url) || /^https:\/\/app\.hey\.com\/(?:feed\/)?$/.test(url) ? url : ""
  }
  // Gmail account slots are small integers; anything else falls back to slot 0.
  function gmailIndex(account) {
    var index = String(account && account.index !== null && account.index !== undefined ? account.index : "0")
    return /^[0-9]{1,3}$/.test(index) ? index : "0"
  }
  function gmailMessageUrl(email) {
    var direct = String(email && email.url || "")
    if (email && email.notification) {
      if (/^https:\/\/app\.hey\.com\//.test(direct)) return "https://app.hey.com/"
      if (/^https:\/\/mail\.google\.com\//.test(direct)) return "https://mail.google.com/mail/"
    }
    var gmailDirect = direct.match(/^https:\/\/mail\.google\.com\/mail\/u\/([0-9]{1,3})\/#(?:inbox|all|starred|important|sent|trash|spam|label\/[^/]+)\/([A-Za-z0-9_-]{1,128})(?:[?#].*)?$/)
    if (gmailDirect) return "https://mail.google.com/mail/u/" + gmailDirect[1] + "/#inbox/" + gmailDirect[2]
    var heyDirect = direct.match(/^https:\/\/app\.hey\.com\/topics\/([0-9]{1,128})(?:[?#].*)?$/)
    if (heyDirect) return "https://app.hey.com/topics/" + heyDirect[1]
    var account = root.accountFor(email.account)
    if (account && account.provider === "hey") {
      var heyThread = String(email.threadId || "").replace(/[^0-9]/g, "")
      return heyThread ? "https://app.hey.com/topics/" + heyThread : ""
    }
    var thread = String(email.threadId || "").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 128)
    return thread ? "https://mail.google.com/mail/u/" + root.gmailIndex(account) + "/#inbox/" + thread : ""
  }
  function openEmail(email) {
    var sourceAccount = root.accountFor(email.account)
    if (sourceAccount && sourceAccount.unavailable === true && !email.url && !email.threadId) {
      root.selectedAccount = sourceAccount.email
      root.reconnectSelectedAccount()
      return
    }
    var direct = root.gmailMessageUrl(email)
    if (direct.length) {
      Quickshell.execDetached(["xdg-open", direct])
      return
    }
    root.openAccountInbox(sourceAccount)
  }
  function reconnectSelectedAccount() {
    var account = root.accountFor(root.selectedAccount)
    root.openAccountInbox(account)
  }
  function saveBrowserTarget(browser) {
    if (browserTargetSaveProc.running) { root.pendingBrowserTargetSave = browser; return }
    browserTargetSaveProc.command = ["node", root.settingsBin, "set-browser", browser]
    browserTargetSaveProc.running = true
  }
  function browserDisplayName(browser) { return browser === "brave" ? "Brave" : browser === "chromium" ? "Chromium" : "Chrome" }
  function installBridge(browser) {
    if (browser !== "chrome") return
    if (bridgeInstallProc.running || flagsBridgeInstallProc.running || bridgeUninstallProc.running) return
    root.bridgeBrowserTarget = browser
    root.bridgeBrowserTargetChosen = true
    root.saveBrowserTarget(browser)
    root.bridgeBrowserAutomatic = false
    root.bridgeUpToDate = false
    root.bridgeStatusKnown = false
    root.bridgeInstallState = root.t("installingBridge")
    bridgeInstallProc.running = true
  }
  function openBrowserExtensionSetup() { root.bridgeInstallState = ""; chromeGuide.show(); root.close() }
  function installFlagsBridge(browser) {
    if (browser !== "chromium" && browser !== "brave") return
    if (bridgeInstallProc.running || flagsBridgeInstallProc.running || bridgeUninstallProc.running) return
    root.bridgeBrowserTarget = browser
    root.bridgeBrowserTargetChosen = true
    root.saveBrowserTarget(browser)
    root.bridgeBrowserAutomatic = true
    root.bridgeUpToDate = false
    root.bridgeStatusKnown = false
    root.bridgeInstallState = root.t("installingBridge")
    flagsBridgeInstallProc.running = true
  }
  function uninstallBridge() {
    if (bridgeInstallProc.running || flagsBridgeInstallProc.running || bridgeUninstallProc.running) return
    root.bridgeInstallState = root.t("removingBridge")
    bridgeUninstallProc.running = true
  }

  function checkBridgeStatus() { if (!bridgeStatusProc.running) { root.bridgeUpToDate = false; root.bridgeStatusKnown = false; root.bridgeStatusText = root.t("checkingExtension"); bridgeStatusProc.running = true } }
  function showSettings() { root.settingsMode = true; root.checkBridgeStatus(); if (!shortcutLoadProc.running) shortcutLoadProc.running = true; if (!root.opened) root.open() }
  function showInbox() { root.settingsMode = false; root.selectedEmailIndex = Math.max(0, Math.min(root.selectedEmailIndex, Math.max(0, root.filteredEmails().length - 1))); Qt.callLater(function() { keyFront.forceActiveFocus(); root.ensureSelectedEmailVisible() }) }
  function cycleAccount(direction) {
    var tabs = ["__all__"]
    for (var i = 0; i < root.accounts.length; i++) tabs.push(root.accounts[i].email)
    var current = tabs.indexOf(root.selectedAccount)
    if (current < 0) current = 0
    root.selectedAccount = tabs[(current + direction + tabs.length) % tabs.length]
    root.selectedEmailIndex = 0
    root.expandedEmailIndex = root.readingMode ? 0 : -1
    Qt.callLater(root.ensureSelectedEmailVisible)
  }
  function setDownloadBodies(enabled) { root.downloadBodies = enabled; root.bodySettingsState = root.t("saving"); bodySettingsProc.command = ["node", root.settingsBin, "set-download-bodies", enabled ? "true" : "false"]; bodySettingsProc.running = true }
  function clearBodies() { root.bodySettingsState = root.t("clearingBodies"); bodySettingsProc.command = ["node", root.settingsBin, "clear-bodies"]; bodySettingsProc.running = true }
  function saveShortcut(value) {
    var key = String(value || "").trim().toUpperCase()
    if (!/^[A-Z]$/.test(key)) { root.shortcutState = root.t("useOneLetter"); return }
    root.shortcutKey = key
    root.shortcutState = root.t("saving")
    shortcutSaveProc.command = ["node", root.settingsBin, "set-shortcut", key]
    shortcutSaveProc.running = true
  }
  function loadThemePalette(raw) {
    var palette = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var match = lines[i].match(/^\s*(red|yellow|orange|green|cyan|blue|magenta|brown)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (match) palette[match[1]] = match[2]
    }
    root.themePalette = palette
  }
  function badgeColor(role) {
    if (root.themePalette[role]) return Color.flatColor(root.themePalette[role], Commons.Color.accent)
    if (role === "urgent") return Commons.Color.urgent
    if (role === "foreground") return Commons.Color.foreground
    if (role === "muted") return Commons.Color.muted
    return Commons.Color.accent
  }
  function applyBadgeLocally(email, normalized, color) {
    var copy = root.accounts.slice(0)
    for (var i = 0; i < copy.length; i++) {
      if (copy[i].email === email) copy[i] = Object.assign({}, copy[i], { initials: normalized, color: color })
    }
    root.accounts = copy
    var emailCopy = root.emails.slice(0)
    for (var k = 0; k < emailCopy.length; k++) {
      if (emailCopy[k].account === email) emailCopy[k] = Object.assign({}, emailCopy[k], { initials: normalized, color: color })
    }
    root.emails = emailCopy
    if (root.hostWidget) {
      var hostCopy = root.hostWidget.accounts.slice(0)
      for (var j = 0; j < hostCopy.length; j++) {
        if (hostCopy[j].email === email) hostCopy[j] = Object.assign({}, hostCopy[j], { initials: normalized, color: color })
      }
      root.hostWidget.accounts = hostCopy
      var hostEmails = root.hostWidget.emails.slice(0)
      for (var h = 0; h < hostEmails.length; h++) {
        if (hostEmails[h].account === email) hostEmails[h] = Object.assign({}, hostEmails[h], { initials: normalized, color: color })
      }
      root.hostWidget.emails = hostEmails
    }
  }
  function startBadgeSave() {
    if (badgeSaveProc.running || !root.pendingBadgeSave) return
    root.activeBadgeSave = root.pendingBadgeSave
    root.pendingBadgeSave = null
    badgeSaveProc.running = true
  }
  function finishBadgeSave() {
    root.activeBadgeSave = null
    if (root.pendingBadgeSave) root.startBadgeSave()
    else if (root.hostWidget) root.hostWidget.refresh(false)
  }
  function saveBadge(email, initials, color) {
    var normalized = String(initials || "").toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 3)
    if (!normalized) return
    var selectedColor = color || "accent"
    root.applyBadgeLocally(email, normalized, selectedColor)
    root.pendingBadgeSave = { email: email, initials: normalized, color: selectedColor }
    root.startBadgeSave()
  }
  function cycleColor(account) {
    var roles = ["accent", "red", "yellow", "orange", "green", "cyan", "blue", "magenta", "brown"]
    var next = roles[(roles.indexOf(account.color) + 1) % roles.length]
    root.saveBadge(account.email, account.initials, next)
  }

  ChromeGuide { id: chromeGuide; panel: root }
  Component.onCompleted: shortcutLoadProc.running = true

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: keyFront
    contentWidth: panel.fittedContentWidth(Style.space(600))
    contentHeight: panel.fittedContentHeight(scroll.contentHeight + fixedChrome.implicitHeight + Style.space(8), Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onMoveRequested: function(dx, dy) { if (root.settingsMode) { if (dx < 0) root.showInbox(); return } if (dx !== 0) root.cycleAccount(dx); else if (dy !== 0) root.moveEmail(dy) }
      onReturnRequested: { if (!root.settingsMode) { root.returnTriggered = true; root.openSelectedEmail(); Qt.callLater(function() { root.returnTriggered = false }) } }
      onActivateRequested: { if (!root.settingsMode && !root.returnTriggered) root.toggleSelectedEmail() }
      onTabRequested: function(direction) { if (!root.settingsMode) root.cycleAccount(direction) }
      onTextKey: function(text) { if (root.settingsMode && (text.toLowerCase() === "i" || text.toLowerCase() === "h")) root.showInbox(); else if (!root.settingsMode && text === ",") root.showSettings() }
      blocked: replyEditor.activeFocus

      // Focused child: sees keys before the shared catcher, which ignores
      // modifiers. Handles Shift+Space (open every message) and R (reply).
      Item {
        id: keyFront
        focus: true
        Keys.onPressed: function(event) {
          if (root.settingsMode || root.replyOpen) return
          if (event.key === Qt.Key_Space && (event.modifiers & Qt.ShiftModifier)) { root.toggleAllEmails(); event.accepted = true; return }
          if ((event.text === "r" || event.text === "R") && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) { root.openReply(); event.accepted = true }
        }
      }

      Column {
        id: fixedChrome
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Style.space(8)
        Row {
          id: headerRow
          width: parent.width
          spacing: Style.space(8)
          // Preferences also open from the bar icon's right click, which is easy
          // to miss. Hovering the header reveals a labeled shortcut instead.
          HoverHandler { id: headerHover }
          Button {
            id: bridgeWarningButton
            visible: root.bridgeNeedsUpdate
            width: visible ? implicitWidth : 0
            text: "!"
            foreground: Commons.Color.urgent
            bordered: false
            tooltipText: root.t("Enable or reload Mailbox Local Bridge in chrome://extensions.")
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.showSettings()
          }
          Text {
            textFormat: Text.PlainText
            text: "󰊫"
            color: Commons.Color.accent
            font.family: "monospace"
            font.pixelSize: Style.font.title
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            textFormat: Text.PlainText
            id: headerTitle
            text: root.selectedAccount === "__all__" ? root.tf("unreadAll", [root.selectedUnread()]) : root.tf("unreadInbox", [root.selectedUnread()])
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            // Long localized titles shrink instead of pushing the buttons past
            // the panel edge. The trailing controls keep their natural width.
            width: Math.min(implicitWidth, Math.max(0, headerRow.width - x - inboxZeroButton.width - markReadButton.width - refreshButton.width - preferencesReveal.width - 5 * headerRow.spacing))
            anchors.verticalCenter: parent.verticalCenter
          }
          Button {
            id: inboxZeroButton
            text: "Inbox 0"
            tooltipText: root.t("Show only messages you have not read yet.")
            active: root.inboxZero
            bordered: root.inboxZero
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.toggleInboxZero()
          }
          Button {
            id: markReadButton
            iconText: "󰇰"
            tooltipText: root.t("markAsRead")
            bordered: false
            onClicked: { Quickshell.execDetached(["node", root.settingsBin, "mark-local-read"]); root.emails = root.emails.map(function(email) { return email.notification ? email : Object.assign({}, email, { read: true }) }); root.accounts = root.accounts.map(function(account) { return Object.assign({}, account, { unread: 0 }) }); root.totalUnread = 0 }
            anchors.verticalCenter: parent.verticalCenter
          }
          Item {
            // Leave exactly the room the trailing buttons need so they never
            // overflow the panel, even while the Preferences label animates.
            width: Math.max(0, parent.width - x - refreshButton.width - preferencesReveal.width - 2 * headerRow.spacing)
            height: Style.space(28)
            Row {
              id: headerSyncStatus
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(5)
              opacity: root.syncing ? 1 : 0
              visible: opacity > 0
              Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
              Text {
                textFormat: Text.PlainText
                text: "󰑐"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                RotationAnimator on rotation { running: root.syncing; from: 0; to: 360; duration: 850; loops: Animation.Infinite }
              }
              Text {
                textFormat: Text.PlainText
                text: root.t("syncingTabs")
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }
          Button {
            id: refreshButton
            iconText: "󰑐"
            bordered: false
            onClicked: root.refresh(root.settingsMode)
            anchors.verticalCenter: parent.verticalCenter
          }
          // The icon stays put at the right edge; hovering the header slides the
          // label out to its left so the button reads as a real Preferences entry.
          Item {
            id: preferencesReveal
            anchors.verticalCenter: parent.verticalCenter
            height: preferencesButton.implicitHeight
            width: preferencesButton.implicitWidth
            clip: true
            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Button {
              id: preferencesButton
              anchors.right: parent.right
              iconText: root.settingsMode ? "󰊫" : ""
              text: headerHover.hovered || hot ? (root.settingsMode ? root.t("openInbox") : root.t("Preferences")) : ""
              bordered: text !== ""
              onClicked: {
                if (root.settingsMode) root.showInbox()
                else root.showSettings()
              }
            }
          }
        }
        PanelSeparator { foreground: Commons.Color.popups.text }
        Flickable {
          visible: !root.settingsMode
          width: parent.width
          height: Style.space(32)
          contentWidth: fixedAccountFilters.implicitWidth
          contentHeight: height
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          Row {
            id: fixedAccountFilters
            spacing: Style.space(6)
            Repeater {
              model: [{ email: "__all__", initials: "ALL", unread: root.totalUnread, color: "accent" }].concat(root.accounts)
              Rectangle {
                property var account: modelData
                width: fixedAccountLabel.implicitWidth + Style.space(18)
                height: Style.space(28)
                radius: Style.cornerRadius
                color: root.selectedAccount === account.email ? Qt.rgba(root.badgeColor(account.color).r, root.badgeColor(account.color).g, root.badgeColor(account.color).b, 0.28) : Qt.rgba(root.badgeColor(account.color).r, root.badgeColor(account.color).g, root.badgeColor(account.color).b, 0.14)
                border.width: root.selectedAccount === account.email ? 1 : 0
                border.color: root.badgeColor(account.color)
                Text { textFormat: Text.PlainText; id: fixedAccountLabel; anchors.centerIn: parent; text: parent.account.initials + " " + (parent.account.unavailable === true ? root.t("connect") : parent.account.unread); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: root.selectedAccount === parent.account.email }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.selectedAccount = parent.account.email; root.selectedEmailIndex = 0; root.expandedEmailIndex = root.readingMode ? 0 : -1; Qt.callLater(root.ensureSelectedEmailVisible) } }
              }
            }
          }
        }
      }

      Flickable {
        id: scroll
        anchors.top: fixedChrome.bottom
        anchors.topMargin: Style.space(8)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: contentColumn
          width: scroll.width
          spacing: Style.space(8)

          Column {
            visible: root.settingsMode
            width: parent.width
            spacing: Style.space(8)
            Text {
              textFormat: Text.PlainText
              text: "Mailbox Local Bridge"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              width: parent.width
              visible: root.bridgeSectionOpen
              text: root.tf("inboxSource", [root.sourceInfo.browser || root.t("unknown"), root.sourceInfo.profile || root.t("defaultProfile")])
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Rectangle {
              width: parent.width
              height: Style.space(30)
              radius: Style.cornerRadius
              color: root.bridgeUpToDate ? Qt.rgba(root.badgeColor("green").r, root.badgeColor("green").g, root.badgeColor("green").b, 0.24) : Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
              border.color: root.bridgeUpToDate ? root.badgeColor("green") : Commons.Color.urgent
              MouseArea { anchors.fill: parent; enabled: root.bridgeUpToDate; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.bridgeSectionExpanded = !root.bridgeSectionExpanded }
              Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.right: uninstallBridgeButton.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(6); text: (root.bridgeUpToDate ? (root.bridgeSectionOpen ? "󰅀 " : "󰅂 ") : "") + root.bridgeStatusText; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true; elide: Text.ElideRight }
              Button { id: uninstallBridgeButton; visible: (root.bridgeInstalled || root.bridgeFlagsConfigured) && root.bridgeSectionOpen; enabled: !bridgeInstallProc.running && !flagsBridgeInstallProc.running && !bridgeUninstallProc.running; anchors.right: parent.right; anchors.rightMargin: Style.space(4); anchors.verticalCenter: parent.verticalCenter; iconText: "󰆴"; bordered: false; onClicked: root.uninstallBridge() }
            }
            Text {
              textFormat: Text.PlainText
              visible: root.bridgeLegacyRegistration && root.bridgeSectionOpen
              width: parent.width
              text: root.bridgeStatusText
              wrapMode: Text.WordWrap
              color: Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Rectangle {
              visible: (root.bridgeStatusKnown || root.bridgeInstallState.length > 0) && root.bridgeSectionOpen
              width: parent.width
              height: bridgeInstallRow.implicitHeight + bridgeInstallStatus.implicitHeight + Style.space(20)
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12)
              border.color: Commons.Color.accent
              Column {
                id: bridgeInstallRow
                width: parent.width - Style.space(14)
                anchors.top: parent.top
                anchors.topMargin: Style.space(7)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(6)
                Text {
                  textFormat: Text.PlainText
                  visible: !root.bridgeUpToDate
                  width: parent.width
                  text: root.t("Chromium and Brave install automatically from Mailbox. Chrome needs a one-time Load unpacked step in its Extensions page.")
                  wrapMode: Text.WordWrap
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
                Flow {
                  width: parent.width
                  spacing: Style.space(8)
                  Button {
                    id: installChromiumBridgeButton
                    text: root.t("Install in Chromium")
                    enabled: !bridgeInstallProc.running && !flagsBridgeInstallProc.running && !bridgeUninstallProc.running
                    onClicked: root.installFlagsBridge("chromium")
                  }
                  Button {
                    id: installBraveBridgeButton
                    text: root.t("Install in Brave")
                    enabled: !bridgeInstallProc.running && !flagsBridgeInstallProc.running && !bridgeUninstallProc.running
                    onClicked: root.installFlagsBridge("brave")
                  }
                  Button {
                    id: installChromeBridgeButton
                    text: root.t("Set up Chrome")
                    enabled: !bridgeInstallProc.running && !flagsBridgeInstallProc.running && !bridgeUninstallProc.running
                    onClicked: root.installBridge("chrome")
                  }
                }
              }
              Text {
                textFormat: Text.PlainText
                id: bridgeInstallStatus
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(7)
                anchors.rightMargin: Style.space(7)
                anchors.top: bridgeInstallRow.bottom
                anchors.topMargin: Style.space(4)
                text: root.bridgeInstallState
                visible: text.length > 0
                wrapMode: Text.WrapAnywhere
                color: text.indexOf("failed:") === 0 ? Commons.Color.urgent : Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
            TextInput {
              visible: root.bridgeStatusKnown && !root.bridgeUpToDate && !root.bridgeBrowserAutomatic && root.bridgeSectionOpen
              width: parent.width
              text: root.bridgeExtensionPath
              readOnly: true
              selectByMouse: true
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              clip: true
            }
            Text {
              textFormat: Text.PlainText
              visible: root.bridgeInstalled && root.bridgeInstallState.length > 0 && root.bridgeSectionOpen
              width: parent.width
              text: root.bridgeInstallState
              wrapMode: Text.WrapAnywhere
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Row {
              width: parent.width
              spacing: Style.space(8)
              Text { textFormat: Text.PlainText; text: root.t("openClosePanel"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
              Text { textFormat: Text.PlainText; text: "SUPER+SHIFT+"; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
              KeyboardInput {
                id: shortcutKeyInput
                width: Style.space(32); height: Style.space(28)
                text: root.shortcutKey
                maximumLength: 1; characterLimit: 1; allowedCharacters: "[A-Za-z]"
                color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.body
                onKeyboardEdited: { if (text.length === 1) root.saveShortcut(text) }
              }
              Text { textFormat: Text.PlainText; text: root.shortcutState; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
            }
            Repeater {
              model: root.sourceInfo.known || []
              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: modelData.browser + " " + modelData.profile + ": " + modelData.emails.join(", ")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
            Row {
              width: parent.width
              spacing: Style.space(8)
              Text { textFormat: Text.PlainText; text: root.t("storedMessagesPerAccount"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
              KeyboardInput {
                id: messageLimitInput
                characterLimit: 3; allowedCharacters: "[0-9]"
                width: Style.space(52); height: Style.space(28)
                text: String(root.maxMessagesPerAccount)
                color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.body
                selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly
                onEditingFinished: { root.maxMessagesPerAccount = Math.max(1, Math.min(Number(text), 200)); Quickshell.execDetached(["node", root.settingsBin, "set-limit", String(root.maxMessagesPerAccount)]); if (root.hostWidget) root.hostWidget.refresh(true) }
              }
              Text { textFormat: Text.PlainText; text: "1–200"; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
            }
            Row {
              width: parent.width
              spacing: Style.space(8)
              Text { textFormat: Text.PlainText; text: root.t("downloadEmailContent"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
              ToggleSwitch { checked: root.downloadBodies; onToggled: root.setDownloadBodies(!root.downloadBodies) }
              Text { textFormat: Text.PlainText; width: parent.width - Style.space(220); text: root.t("downloadEmailContentHint"); wrapMode: Text.WordWrap; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
            }
            Row {
              width: parent.width
              spacing: Style.space(8)
              Button { text: root.t("clearDownloadedContent"); onClicked: root.clearBodies() }
              Text { textFormat: Text.PlainText; text: root.bodySettingsState; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
            }
            Item { width: 1; height: Style.space(4) }
            Text {
              textFormat: Text.PlainText
              text: root.t("accountBadges")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: root.t("themeColorsHint")
              width: parent.width
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
            Repeater {
              model: root.accounts
              Row {
                property var account: modelData
                width: parent.width
                spacing: Style.space(8)
                Rectangle {
                  property var account: parent.account
                  width: Style.space(28)
                  height: Style.space(28)
                  radius: width / 2
                  color: account.notificationHealthy ? Qt.rgba(root.badgeColor("green").r, root.badgeColor("green").g, root.badgeColor("green").b, 0.24) : Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.18)
                  border.width: 1
                  border.color: account.notificationHealthy ? root.badgeColor("green") : Commons.Color.urgent
                  Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: parent.account.notificationHealthy ? "✓" : "!"; color: parent.account.notificationHealthy ? root.badgeColor("green") : Commons.Color.urgent; font.family: Style.font.family; font.pixelSize: Style.font.body; font.bold: true }
                  MouseArea {
                    id: notificationStatusMouse
                    anchors.fill: parent
                    enabled: true
                    hoverEnabled: true
                    cursorShape: parent.account.notificationPermission === "denied" ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: { if (parent.account.notificationPermission === "denied") root.openAccountNotificationSettings(parent.account) }
                  }
                  PanelToolTip {
                    visible: notificationStatusMouse.containsMouse
                    text: root.receptionDetail(parent.account)
                    fontFamily: Style.font.family
                  }
                }
                Rectangle {
                  width: Style.space(28)
                  height: Style.space(28)
                  radius: width / 2
                  color: root.badgeColor(parent.account.color)
                  Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: parent.parent.account.initials; color: Commons.Color.background; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                }
                KeyboardInput {
                  id: initialsInput
                  width: Style.space(52)
                  height: Style.space(28)
                  text: parent.account.initials
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  selectByMouse: true
                  maximumLength: 3
                  onEditingFinished: root.saveBadge(parent.account.email, text, parent.account.color)
                }
                Text { textFormat: Text.PlainText; width: Style.space(150); text: parent.account.label || parent.account.email; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                Repeater {
                  model: [{ role: "accent", label: "A" }, { role: "red", label: "R" }, { role: "yellow", label: "Y" }, { role: "orange", label: "O" }, { role: "green", label: "G" }, { role: "cyan", label: "C" }, { role: "blue", label: "B" }, { role: "magenta", label: "M" }, { role: "brown", label: "N" }]
                  Rectangle {
                    width: Style.space(18)
                    height: Style.space(18)
                    radius: width / 2
                    color: root.badgeColor(modelData.role)
                    border.width: modelData.role === parent.account.color ? 2 : 0
                    border.color: Commons.Color.popups.text
                    Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: modelData.label; color: Commons.Color.background; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.saveBadge(parent.parent.account.email, initialsInput.text, modelData.role) }
                  }
                }
                Button {
                  iconText: "󰆴"
                  tooltipText: root.t("Remove account from Mailbox")
                  bordered: false
                  enabled: !accountActionProc.running
                  onClicked: { root.accountToRemove = parent.account; root.accountActionState = "" }
                }
              }
            }
            Column {
              width: parent.width
              spacing: Style.space(6)
              visible: root.accountToRemove !== null
              Text { textFormat: Text.PlainText; width: parent.width; wrapMode: Text.WordWrap; text: root.tf("Remove %1 from Mailbox? Saved drafts will be kept. This does not change your email account.", [root.accountToRemove ? root.accountToRemove.label || root.accountToRemove.email : ""]); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.caption }
              Row {
                spacing: Style.space(8)
                Button { text: root.t("Remove account"); enabled: !accountActionProc.running; onClicked: { root.accountAction = "remove-account"; accountActionProc.stdinEnabled = true; accountActionProc.running = true } }
                Button { text: root.t("Cancel"); enabled: !accountActionProc.running; onClicked: root.accountToRemove = null }
              }
            }
            Button {
              visible: root.removedAccounts.length > 0
              text: root.tf("Restore removed accounts (%1)", [root.removedAccounts.length])
              enabled: !accountActionProc.running
              onClicked: { root.accountToRemove = null; root.accountAction = "restore-accounts"; accountActionProc.stdinEnabled = true; accountActionProc.running = true }
            }
            Text { textFormat: Text.PlainText; visible: text.length > 0; width: parent.width; wrapMode: Text.WordWrap; text: root.accountActionState; color: Commons.Color.urgent; font.family: Style.font.family; font.pixelSize: Style.font.caption }
          }

          Text {
            textFormat: Text.PlainText
            visible: text.length > 0
            width: parent.width - Style.space(16)
            anchors.horizontalCenter: parent.horizontalCenter
            text: [root.staleNotice(), root.receptionWarnings(), root.fetchMessage].filter(function(part) { return part.length > 0 }).join("\n")
            wrapMode: Text.WordWrap
            color: root.fetchStatus === "login-required" || root.fetchStatus === "unavailable" || root.staleNotice().length > 0 || root.receptionWarnings().length > 0 ? Commons.Color.urgent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Rectangle {
            property var selectedInfo: root.accountFor(root.selectedAccount)
            visible: !root.settingsMode && selectedInfo && selectedInfo.unavailable === true
            width: parent.width - Style.space(16)
            height: reconnectRow.implicitHeight + Style.space(14)
            anchors.horizontalCenter: parent.horizontalCenter
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
            border.color: Commons.Color.urgent
            Row {
              id: reconnectRow
              width: parent.width - Style.space(14)
              anchors.centerIn: parent
              spacing: Style.space(8)
              Text {
                textFormat: Text.PlainText
                width: parent.width - reconnectButton.implicitWidth - Style.space(8)
                text: root.t("gmailNotConnected")
                wrapMode: Text.WordWrap
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
              Button {
                id: reconnectButton
                visible: root.bridgeStatusKnown
                text: root.bridgeInstalled ? root.t("connect") : root.t("installBridge")
                onClicked: root.bridgeInstalled ? root.reconnectSelectedAccount() : root.showSettings()
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          Rectangle {
            id: replyCard
            visible: root.replyOpen && !root.settingsMode
            width: parent.width
            height: replyColumn.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.10)
            border.color: Commons.Color.accent
            Column {
              id: replyColumn
              width: parent.width - Style.space(20)
              anchors.centerIn: parent
              spacing: Style.space(8)
              Text { textFormat: Text.PlainText; width: parent.width; text: "󰑚 " + root.tf("Reply to %1", [root.replyEmail ? root.replyEmail.from : ""]); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.body; font.bold: true; elide: Text.ElideRight }
              Text { textFormat: Text.PlainText; width: parent.width; text: root.replyEmail ? (root.replyEmail.subject || root.t("noSubject")) : ""; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; elide: Text.ElideRight }
              Rectangle {
                width: parent.width
                height: Math.max(Style.space(140), replyEditor.contentHeight + Style.space(16))
                radius: Style.cornerRadius
                color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.6)
                border.color: replyEditor.activeFocus ? Commons.Color.accent : Qt.rgba(Commons.Color.muted.r, Commons.Color.muted.g, Commons.Color.muted.b, 0.5)
                KeyboardEditor {
                  id: replyEditor
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  readOnly: true
                  activeFocusOnPress: true
                  textFormat: TextEdit.PlainText
                  wrapMode: TextEdit.Wrap
                  selectByMouse: true
                  color: Commons.Color.popups.text
                  selectionColor: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  onTextChanged: { if (activeFocus || root.replyOpen) { root.replyDirty = true; draftSaveTimer.restart() } }
                  onCloseRequested: root.closeReply()
                  onSubmitRequested: root.sendReplyToBrowser()
                  onPasteRequested: root.pasteReply()
                }
                Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.top: parent.top; anchors.margins: Style.space(8); visible: replyEditor.text.length === 0; text: root.t("Write your reply…"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.body }
              }
              Text { textFormat: Text.PlainText; width: parent.width; text: root.t("Mailbox opens the reply in your account with this text. Review it there and press Send."); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; wrapMode: Text.WordWrap }
              Item {
                width: parent.width
                height: Style.space(32)
                Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.right: replyButtons.left; anchors.rightMargin: Style.space(8); anchors.verticalCenter: parent.verticalCenter; text: root.replyState; color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; elide: Text.ElideRight }
                Row {
                  id: replyButtons
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)
                  Button { iconText: "󰆴"; tooltipText: root.t("Discard draft"); bordered: false; onClicked: root.discardReply() }
                  Button { text: root.t("Close"); bordered: false; onClicked: root.closeReply() }
                  Button { text: root.replyEmail && root.replyEmail.provider === "hey" ? root.t("Reply in HEY") : root.t("Reply in Gmail"); iconText: "󰒊"; tooltipText: "Ctrl+Enter"; bordered: true; enabled: replyEditor.text.trim().length > 0 && !draftOpenProc.running; onClicked: root.sendReplyToBrowser() }
                }
              }
            }
          }

          Rectangle {
            visible: !root.replyOpen && (root.fetchStatus === "login-required" || root.filteredEmails().length === 0)
            width: Style.space(130)
            height: Style.space(32)
            anchors.horizontalCenter: parent.horizontalCenter
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
            border.color: Commons.Color.accent
            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: root.fetchStatus === "login-required" ? root.t("openGmail") : root.t("openInbox")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openInbox()
            }
          }

          Repeater {
            id: emailRepeater
            model: root.listedEmails
            Column {
              id: emailRow
              visible: !root.settingsMode && !root.replyOpen
              width: contentColumn.width
              spacing: Style.space(6)
              // A dated divider opens each day, in the reader's language.
              readonly property bool firstOfDay: index === 0 || root.dayKey(root.listedEmails[index - 1]) !== root.dayKey(modelData)
              Item {
                visible: emailRow.firstOfDay && root.dayKey(modelData) !== ""
                width: parent.width
                height: dayLabel.implicitHeight + Style.space(6)
                Rectangle { anchors.left: parent.left; anchors.right: dayLabel.left; anchors.rightMargin: Style.space(8); anchors.verticalCenter: dayLabel.verticalCenter; height: 1; color: Qt.rgba(Commons.Color.muted.r, Commons.Color.muted.g, Commons.Color.muted.b, 0.5) }
                Text { textFormat: Text.PlainText; id: dayLabel; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; text: root.dayLabel(modelData); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                Rectangle { anchors.left: dayLabel.right; anchors.right: parent.right; anchors.leftMargin: Style.space(8); anchors.verticalCenter: dayLabel.verticalCenter; height: 1; color: Qt.rgba(Commons.Color.muted.r, Commons.Color.muted.g, Commons.Color.muted.b, 0.5) }
              }
              Rectangle {
                width: contentColumn.width
                height: emailColumn.implicitHeight + Style.space(14)
                // Read messages stay listed without the unread tint and weight.
                color: Qt.rgba(root.badgeColor(modelData.color).r, root.badgeColor(modelData.color).g, root.badgeColor(modelData.color).b, (root.selectedEmailIndex === index ? 0.12 : 0) + (modelData.read ? 0.04 : 0.16))
                border.width: root.selectedEmailIndex === index ? 1 : 0
                border.color: root.badgeColor(modelData.color)
                radius: Style.cornerRadius
                onHeightChanged: { if (root.selectedEmailIndex === index) Qt.callLater(root.ensureSelectedEmailVisible) }

                Column {
                  id: emailColumn
                  width: parent.width - Style.space(16)
                  anchors.centerIn: parent
                  spacing: Style.space(2)
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: (modelData.notification ? "󰇮 " : (root.isExpanded(index, modelData) ? "󰁅 " : "󰁝 ")) + (root.hasDraft(modelData) ? "󰏫 " : "") + (root.selectedAccount === "__all__" && !modelData.notification ? "[" + (modelData.initials || "?") + "] " : "") + modelData.from + (root.displayDate(modelData) ? " · " + root.displayDate(modelData) : "")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: !modelData.read
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: modelData.subject || root.t("noSubject")
                    color: modelData.read ? Qt.darker(Commons.Color.popups.text, 1.2) : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: !modelData.read
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: root.isExpanded(index, modelData) ? root.emailBodyText(modelData) : modelData.snippet
                    color: Qt.darker(Commons.Color.popups.text, 1.3)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: root.isExpanded(index, modelData) ? Text.ElideNone : Text.ElideRight
                    wrapMode: root.isExpanded(index, modelData) ? Text.WordWrap : Text.NoWrap
                    maximumLineCount: root.isExpanded(index, modelData) ? 0 : 1
                  }
                }
                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.openEmail(modelData)
                }
              }
            }
          }
        }
      }
    }
  }

  onOpenedChanged: {
    if (!root.opened) root.saveReplyNow()
    if (root.opened) {
      root.refreshDrafts()
      if (!shortcutLoadProc.running) shortcutLoadProc.running = true
      Qt.callLater(function() { keyFront.forceActiveFocus() })
      root.checkBridgeStatus()
      if (root.hostWidget) root.hostWidget.refresh()
    }
  }
}
