import QtQuick
import Quickshell.Io

// Brings the text of the Gmail message being read, and its pictures, through
// the browser extension. Only what the reader shows is ever asked for.
Item {
  id: fetcher
  required property var app
  property string helper: Qt.resolvedUrl("bin/mailbox-fetch.js").toString().replace("file://", "")
  // By message key. The inbox is reread from disk all the time, so what just
  // arrived is kept here and never flickers away.
  property var bodies: ({})
  property var states: ({})
  // By message key, size and position: { path, width, height } once it arrived.
  property var pictures: ({})
  property var pictureQueue: []
  property var target: null
  property var pictureTarget: null

  function bodyOf(email) {
    if (!email) return null
    var got = bodies[app.emailKey(email)]
    return got && !(email.body && email.body.capturedAt > got.capturedAt) ? got : email.body || null
  }
  function stateOf(email) { return email ? states[app.emailKey(email)] || "" : "" }
  function supported(email) { return !!email && app.downloadBodies && email.provider !== "hey" && !email.notification && !!email.threadId }
  function needed(email) {
    if (!supported(email)) return false
    var body = bodyOf(email)
    return !body || body.fetched !== true || Number(email.dateSort || 0) > Number(body.capturedAt || 0)
  }
  function want() { settle.restart() }
  function retry() { mark(app.currentEmail, ""); start() }
  function mark(email, state) { var next = Object.assign({}, states); next[app.emailKey(email)] = state; states = next }
  function start() {
    var email = app.currentEmail
    if (!app.reading || textProc.running || !needed(email) || stateOf(email)) return
    target = email
    mark(email, "loading")
    textProc.running = true
  }

  function pictureKey(email, message, image, size) { return [app.emailKey(email), size, message, image].join("\u0001") }
  function pictureOf(email, message, image, size) { return email ? pictures[pictureKey(email, message, image, size)] || null : null }
  function wantPictures(email, picks, size) {
    if (!supported(email)) return
    var next = Object.assign({}, pictures)
    var fresh = picks.filter(function(pick) {
      var key = pictureKey(email, pick.message, pick.image, size)
      if (next[key] && next[key].state !== "failed") return false
      next[key] = { state: "loading" }
      return true
    })
    if (!fresh.length) return
    pictures = next
    // The large one someone is looking at goes before any row of small ones.
    var job = { email: email, picks: fresh.slice(0, 24), size: size }
    pictureQueue = size === "full" ? [job].concat(pictureQueue) : pictureQueue.concat([job])
    nextPictures()
  }
  function nextPictures() {
    if (pictureProc.running || !pictureQueue.length) return
    pictureTarget = pictureQueue[0]
    pictureQueue = pictureQueue.slice(1)
    pictureProc.running = true
  }
  function safePath(path) { return /^\/[^\n]*\/\.cache\/omarchy\/mailbox\/images\/[a-f0-9]{64}\.(?:png|jpg)$/.test(path || "") ? path : "" }
  function forget() { bodies = ({}); states = ({}); pictures = ({}) }

  // Moving quickly through the list asks for nothing on the way.
  Timer { id: settle; interval: 180; onTriggered: fetcher.start() }

  // Requests go over stdin, never argv.
  Process {
    id: textProc
    property string output: ""
    command: ["node", fetcher.helper]
    stdinEnabled: true
    onStarted: { output = ""; write(JSON.stringify({ account: fetcher.target.account, threadId: fetcher.target.threadId }) + "\n") }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: textProc.output = text }
    onExited: {
      var state = "failed"
      try {
        var result = JSON.parse(output)
        state = result.state || "failed"
        if (result.body) {
          var next = Object.assign({}, fetcher.bodies)
          next[fetcher.app.emailKey(fetcher.target)] = result.body
          fetcher.bodies = next
        }
      } catch (_) {}
      fetcher.mark(fetcher.target, state === "ok" ? "" : state)
      fetcher.want()
    }
  }
  Process {
    id: pictureProc
    property string output: ""
    command: ["node", fetcher.helper]
    stdinEnabled: true
    onStarted: { var job = fetcher.pictureTarget; output = ""; write(JSON.stringify({ account: job.email.account, threadId: job.email.threadId, images: job.picks, size: job.size }) + "\n") }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: pictureProc.output = text }
    onExited: {
      var job = fetcher.pictureTarget, next = Object.assign({}, fetcher.pictures)
      job.picks.forEach(function(pick) { next[fetcher.pictureKey(job.email, pick.message, pick.image, job.size)] = { state: "failed" } })
      try {
        JSON.parse(output).images.forEach(function(item) {
          var path = fetcher.safePath(item.path)
          if (path) next[fetcher.pictureKey(job.email, item.message, item.image, job.size)] = { state: "ok", path: path, width: Number(item.width) || 1, height: Number(item.height) || 1 }
        })
      } catch (_) {}
      fetcher.pictures = next
      fetcher.nextPictures()
    }
  }
}
