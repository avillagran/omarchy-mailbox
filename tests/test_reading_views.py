#!/usr/bin/env python3
"""Run the real fetcher and picture gallery against a made-up helper."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILES = {
  "Commons/Style.qml": """pragma Singleton
import QtQuick
QtObject {
  property var font: ({ family: "monospace", body: 12, bodySmall: 11, caption: 10, heading: 14 })
  property int cornerRadius: 0
  property color hoverFill: "transparent"
  function space(value) { return value }
}
""",
  "Commons/Color.qml": """pragma Singleton
import QtQuick
QtObject { property color accent: "red" }
""",
  "Ui/Button.qml": """import QtQuick
Item { property string text; property string iconText; property string tooltipText; property bool bordered; property int fontSize; signal clicked() }
""",
  "helper.js": """const fs = require('fs');
process.stdin.once('data', data => {
  const ask = JSON.parse(data);
  fs.appendFileSync(process.env.ASKED, JSON.stringify(ask) + '\\n');
  if (ask.threadId === 'slow') return setTimeout(() => process.exit(0), 20000);
  if (ask.images) console.log(JSON.stringify({ state: 'ok', images: ask.images.map(pick => ({ ...pick, path: '' })) }));
  else console.log(JSON.stringify({ state: 'ok', body: { capturedAt: ask.stored ? 5 : Date.now(), fetched: !ask.stored, messages: [{ text: 'x' }] } }));
  process.exit(0);
});
""",
  "shell.qml": """import QtQuick
import Quickshell
Scope {
  id: root
  function mail(thread, more) { return Object.assign({ account: "a@b.test", threadId: thread, dateSort: Date.now() + 86400000 }, more || {}) }
  function letter(count, kind) { var images = []; for (var i = 0; i < count; i++) images.push({ kind: kind, name: "p" + i }); return { at: 0, images: images, files: [] } }
  QtObject {
    id: app
    property var fetcher: fetcher
    property bool downloadBodies: true
    property bool reading: true
    property var currentEmail: null
    property color softText: "white"
    property color lineColor: "white"
    onCurrentEmailChanged: fetcher.want()
    function emailKey(email) { return email ? email.account + "/" + email.threadId : "" }
    function tf(key) { return key }
  }
  MailFetcher { id: fetcher; app: app; helper: Quickshell.shellPath("helper.js") }
  MailPictures { id: gallery; app: app; mail: root.mail("none"); message: root.letter(0, "") ; width: 400 }
  function show(thread, message, more) { var next = root.mail(thread, more); app.currentEmail = next; gallery.mail = next; gallery.message = message }
  property int step: 0
  Timer {
    interval: 900; repeat: true; running: true; triggeredOnStart: true
    onTriggered: {
      var step = root.step++
      if (step === 0) root.show("future", root.letter(0, ""))
      else if (step === 2) root.show("first", root.letter(1, "remote"))
      else if (step === 3) { gallery.remoteShownFor = gallery.messageKey }
      else if (step === 4) { root.show("second", root.letter(1, "remote")); console.log("SHOWN", gallery.remoteShown) }
      else if (step === 5) root.show("many", root.letter(30, "attached"))
      else if (step === 6) { app.reading = false; root.show("closed", root.letter(2, "attached")) }
      else if (step === 7) { app.reading = true; root.show("stored", root.letter(0, ""), { provider: "hey", bodyAt: 5 }) }
      else if (step === 8) { console.log("STORED", !!fetcher.bodyOf(app.currentEmail)); root.show("slow", root.letter(0, "")) }
      else if (step === 9) root.show("kept", root.letter(0, ""), { provider: "hey", bodyAt: 5 })
      else if (step === 10) { console.log("KEPT", !!fetcher.bodyOf(app.currentEmail)); root.show("behind", root.letter(0, "")) }
      else if (step === 11) { console.log("BEHIND", fetcher.stateOf(app.currentEmail)); Qt.quit() }
    }
  }
}
""",
}


def check(name, condition, detail=""):
  if not condition:
    raise AssertionError(f"{name}: {detail}")
  print(f"PASS {name}")


with tempfile.TemporaryDirectory() as directory:
  home = Path(directory)
  for name, text in FILES.items():
    (home / name).parent.mkdir(exist_ok=True)
    (home / name).write_text(text)
  for name in ("MailFetcher.qml", "MailPictures.qml"):
    shutil.copy(ROOT / name, home / name)
  log = home / "asked.log"
  log.touch()
  result = subprocess.run(["qs", "-p", str(home / "shell.qml")], env={**os.environ, "HOME": directory, "ASKED": str(log), "QT_QPA_PLATFORM": "offscreen"}, capture_output=True, text=True, timeout=25)
  output = result.stdout + result.stderr
  asked = [json.loads(line) for line in log.read_text().splitlines()]
  texts = [item["threadId"] for item in asked if "images" not in item and not item.get("stored")]
  pictures = {}
  for item in asked:
    if "images" in item:
      pictures.setdefault(item["threadId"], []).append(len(item["images"]))
  check("a message dated in the future is requested once", texts.count("future") == 1, str(asked) + output)
  check("linked pictures load for the message whose button was pressed", pictures.get("first") == [1], str(asked) + output)
  check("that choice does not reach the next message", "SHOWN false" in output and "second" not in pictures, str(asked) + output)
  check("a long row of pictures is requested whole, in parts", sorted(pictures.get("many", [])) == [6, 24], str(pictures) + output)
  check("nothing is requested while Mailbox is closed", "closed" not in pictures and "closed" not in texts, str(asked))
  check("a text already on this computer is read without Gmail", "STORED true" in output and "stored" not in texts, str(asked) + output)
  check("a kept text does not wait for the request of another message", "slow" in texts and "KEPT true" in output, str(asked) + output)
  check("a message waiting its turn says it is loading", "BEHIND loading" in output and "behind" not in texts, str(asked) + output)
