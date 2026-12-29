import QtQuick
import Quickshell.Io

// Brings the text of the message being read, first from this computer and then,
// for Gmail, through the browser extension, along with its pictures. Only what
// the reader shows is ever asked for.
Item {
  id: fetcher
  required property var app
  property string helper: Qt.resolvedUrl("bin/mailbox-fetch.js").toString().replace("file://", "")
  // By message key, for the messages opened last. The list never carries texts.
  readonly property int remembered: 30
  property var recent: []
  property var bodies: ({})
  property var states: ({})
  // By message key, size and position: { path, width, height } once it arrived.
  property var pictures: ({})
  property var pictureQueue: []
  // What was already asked for, so a message with an odd date or a text that
  // could not be kept is not requested over and over.
  property var askedDisk: ({})
  property var askedGmail: ({})
  property var target: null
  property bool fromDisk: false
  property string lastKey: ""
  property var pictureTarget: null
  // Goes up when downloaded content is cleared; older answers are dropped.
  property int generation: 0

  function bodyOf(email) { return email ? bodies[app.emailKey(email)] || null : null }
  function stateOf(email) { return email ? states[app.emailKey(email)] || "" : "" }
  function readable(email) { return !!email && app.downloadBodies && !email.notification && !!email.threadId }
  function supported(email) { return readable(email) && email.provider !== "hey" }
  function neededFromDisk(email) {
    var body = bodyOf(email), stored = Number(email.bodyAt || 0)
    return stored > Number(body && body.capturedAt || 0) && askedDisk[app.emailKey(email)] !== stored
  }
  function neededFromGmail(email) {
    if (!supported(email)) return false
    var body = bodyOf(email), stamp = Number(email.dateSort || 0)
    if (!body || body.fetched !== true) return true
    return stamp > Number(body.capturedAt || 0) && askedGmail[app.emailKey(email)] !== stamp
  }
  function want() {
    dropStaleJobs()
    // Coming back to a message that failed is reason enough to try again.
    var key = app.reading ? app.emailKey(app.currentEmail) : ""
    if (key !== lastKey) { lastKey = key; if (key && stateOf(app.currentEmail) !== "loading") mark(app.currentEmail, "") }
    settle.restart()
  }
  // The text is on this computer and about to show; there is nothing to report.
  function arriving(email) { return readable(email) && !bodyOf(email) && (neededFromDisk(email) || textProc.running && fromDisk && app.emailKey(target) === app.emailKey(email)) }
  function retry() { mark(app.currentEmail, ""); start() }
  function put(map, key, value) { var next = Object.assign({}, map); next[key] = value; return next }
  function mark(email, state) { var next = Object.assign({}, states); next[app.emailKey(email)] = state; states = next }
  function start() {
    var email = app.currentEmail
    if (!app.reading || textProc.running || !readable(email)) return
    var disk = neededFromDisk(email)
    if (!disk && (!neededFromGmail(email) || stateOf(email))) return
    target = email
    fromDisk = disk
    var key = app.emailKey(email)
    if (disk) askedDisk = put(askedDisk, key, Number(email.bodyAt || 0))
    else { askedGmail = put(askedGmail, key, Number(email.dateSort || 0)); mark(email, "loading") }
    textProc.asked = generation
    textProc.running = true
  }
  // Keeps the last messages opened and lets go of the rest.
  function remember(key) {
    var next = recent.filter(function(item) { return item !== key }).concat([key])
    var gone = next.slice(0, Math.max(0, next.length - remembered))
    recent = next.slice(gone.length)
    if (!gone.length) return
    function without(map, matches) { var kept = {}; for (var item in map) if (!gone.some(function(old) { return matches(item, old) })) kept[item] = map[item]; return kept }
    function same(item, old) { return item === old }
    bodies = without(bodies, same)
    states = without(states, same)
    askedDisk = without(askedDisk, same)
    askedGmail = without(askedGmail, same)
    pictures = without(pictures, function(item, old) { return item.indexOf(old + "\u0001") === 0 })
  }

  function pictureKey(email, message, image, size) { return [app.emailKey(email), size, message, image].join("\u0001") }
  function pictureOf(email, message, image, size) { return email ? pictures[pictureKey(email, message, image, size)] || null : null }
  function wantPictures(email, picks, size) {
    if (!app.reading || !supported(email)) return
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
    var jobs = []
    for (var at = 0; at < fresh.length; at += 24) jobs.push({ email: email, picks: fresh.slice(at, at + 24), size: size })
    pictureQueue = size === "full" ? jobs.concat(pictureQueue) : pictureQueue.concat(jobs)
    nextPictures()
  }
  function nextPictures() {
    if (pictureProc.running || !pictureQueue.length) return
    pictureTarget = pictureQueue[0]
    pictureQueue = pictureQueue.slice(1)
    pictureProc.asked = generation
    pictureProc.running = true
  }
  // Pictures of a message no longer on screen are not worth waiting for.
  function dropStaleJobs() {
    var current = app.emailKey(app.currentEmail)
    var stale = pictureQueue.filter(function(job) { return app.emailKey(job.email) !== current })
    if (!stale.length) return
    var next = Object.assign({}, pictures)
    stale.forEach(function(job) { job.picks.forEach(function(pick) { delete next[pictureKey(job.email, pick.message, pick.image, job.size)] }) })
    pictures = next
    pictureQueue = pictureQueue.filter(function(job) { return app.emailKey(job.email) === current })
  }
  function safePath(path) { return /^\/[^\n]*\/\.cache\/omarchy\/mailbox\/images\/[a-f0-9]{64}\.(?:png|jpg)$/.test(path || "") ? path : "" }
  function forget() { generation++; recent = []; bodies = ({}); states = ({}); pictures = ({}); pictureQueue = []; askedDisk = ({}); askedGmail = ({}) }

  // Moving quickly through the list asks for nothing on the way.
  Timer { id: settle; interval: 180; onTriggered: fetcher.start() }

  // Requests go over stdin, never argv.
  // The helper gives up by itself before this.
  Timer { interval: 30000; running: textProc.running; onTriggered: textProc.running = false }
  Timer { interval: 30000; running: pictureProc.running; onTriggered: pictureProc.running = false }
  Process {
    id: textProc
    property string output: ""
    property int asked: 0
    command: ["node", fetcher.helper]
    stdinEnabled: true
    onStarted: { output = ""; write(JSON.stringify({ account: fetcher.target.account, threadId: fetcher.target.threadId, stored: fetcher.fromDisk }) + "\n") }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: textProc.output = text }
    onExited: {
      var state = "failed", key = fetcher.app.emailKey(fetcher.target)
      if (asked !== fetcher.generation) { output = ""; fetcher.want(); return }
      try {
        var result = JSON.parse(output)
        state = result.state || "failed"
        if (result.body) fetcher.bodies = fetcher.put(fetcher.bodies, key, result.body)
      } catch (_) {}
      output = ""
      fetcher.remember(key)
      if (!fetcher.fromDisk) fetcher.mark(fetcher.target, state === "ok" ? "" : state)
      fetcher.want()
    }
  }
  Process {
    id: pictureProc
    property string output: ""
    property int asked: 0
    command: ["node", fetcher.helper]
    stdinEnabled: true
    onStarted: { var job = fetcher.pictureTarget; output = ""; write(JSON.stringify({ account: job.email.account, threadId: job.email.threadId, images: job.picks, size: job.size }) + "\n") }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: pictureProc.output = text }
    onExited: {
      if (asked !== fetcher.generation) { fetcher.nextPictures(); return }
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
