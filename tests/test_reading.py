#!/usr/bin/env python3
"""Reading a message on request: the page, its pictures and the limits."""
import base64
import json
import os
import stat
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from fake_browser import ROOT, FakeBrowser, attachments, page, png

ACCOUNT, THREAD = "camila@taller.test", "18a2c0d11ffee001"
DECIMAL = str(int(THREAD, 16))


def check(name, condition, detail=""):
  if not condition:
    raise AssertionError(f"{name}: {detail}")
  print(f"PASS {name}")


def parse(html):
  result = subprocess.run(["python3", "-I", str(ROOT / "bin/mailbox-print-parse.py")], input=html.encode(), capture_output=True, timeout=10)
  return json.loads(result.stdout) if result.returncode == 0 else None


def test_page():
  remote = "https://ci6.googleusercontent.com/proxy/abcdefghijklmnopqrstuvwx=s0-d-e1-ft"
  body = ('<div style="display:none">PREHEADER<span>x</span></div><p>Uno &amp; dos</p><p>Tres<br>cuatro</p><ul><li>a<li>b</ul>'
          f'<table><tr><td>c1<td>c2<tr><td>d1<td>d2</table><pre>  k\n    v</pre><img src="{remote}#https://t.test/p.gif" width=1 height=1>'
          f'<img alt="Oferta" src="{remote}#https://t.test/b.png" width=600><img src="https://evil.test/a.png"><img src="file:///etc/passwd">'
          f'<img alt="foto" src="?ui=2&amp;view=att&amp;th={THREAD}&amp;attid=0.1&amp;disp=emb&amp;realattid=ii_1&amp;zw"><script>bad()</script>'
          f'<img alt="oculta" style="display:none" src="{remote}x" width=90><img alt="fuera" src="https://ci6.googleusercontent.com/proxy/../../abcdefghijklmnopqrstu">'
          f'<table class="att"><tr><td><a href="?view=att&amp;th={THREAD}&amp;attid=0.9">x</a><b>falsa.pdf</b></table>'
          '<table class="message"><tr><td>anidado</table>')
  result = parse(page(ACCOUNT, [("Marta Rivas", "marta@sur.test", "22 dic", body, attachments(THREAD, ["foto.png", "plan.pdf", "&lt;b&gt;x.webp"])), ("Camila", ACCOUNT, "23 dic", "Sí.", "")]))
  first, second = result["messages"]
  check("print page names its account", result["account"] == ACCOUNT)
  check("each message keeps its sender, address and date", (first["from"], first["address"], first["date"], second["from"]) == ("Marta Rivas", "marta@sur.test", "22 dic", "Camila"), str(first))
  check("message text reads like the message", first["text"] == "Uno & dos\n\nTres\ncuatro\n\n• a\n• b\n\nc1 c2\nd1 d2\n\n  k\n    v\n\nxfalsa.pdf\n\nanidado", repr(first["text"]))
  check("scripts, hidden text and tracking pixels are left out", "bad" not in json.dumps(first) and "PREHEADER" not in first["text"] and len([item for item in first["images"] if item["kind"] == "remote"]) == 1)
  check("only Google-hosted pictures are kept", "evil" not in json.dumps(result) and "passwd" not in json.dumps(result))
  check("a picture shown in the text is not repeated as an attachment", [(item["kind"], item["name"]) for item in first["images"]] == [("remote", "Oferta"), ("inline", "foto"), ("attached", "<b>x.webp")], str(first["images"]))
  check("other files are listed apart", [(item["name"], item["size"]) for item in first["files"]] == [("plan.pdf", "6K")], str(first["files"]))
  check("a sender cannot forge an attachment", "0.9" not in json.dumps(result))
  check("a page that is not a conversation is refused", parse("<html><title>Sign in</title><body>Sign in</body>") is None and parse("") is None)
  start = time.monotonic()
  parse(page(ACCOUNT, [("a", "a@b.test", "1", "<div>x" * 60000, "")]))
  check("deeply nested markup stays quick", time.monotonic() - start < 4, f"{time.monotonic() - start:.1f}s")


def ask(home, request, wait=8000):
  result = subprocess.run(["node", str(ROOT / "bin/mailbox-fetch.js")], env={**os.environ, "HOME": str(home), "MAILBOX_FETCH_WAIT_MS": str(wait)}, input=json.dumps(request) + "\n", capture_output=True, text=True, timeout=20)
  check("reader helper answers", result.returncode == 0, result.stderr)
  return json.loads(result.stdout)


def test_reading():
  with tempfile.TemporaryDirectory() as directory:
    home = Path(directory)
    cache = home / ".cache/omarchy/mailbox"
    cache.mkdir(parents=True)
    now = int(time.time() * 1000)
    bridge = cache / "bridge.json"
    row = dict(subject="Hola", dateTimestamp=now, unread=True, lastSeenAt=now, **{"from": "Marta"})
    # As stored by earlier versions: the feed's copy and the page's copy.
    bridge.write_text(json.dumps(dict(accounts={ACCOUNT: dict(account=ACCOUNT, provider="gmail", index="1", unread=1, emails=[
      dict(row, threadId=DECIMAL, key=f"thread:{DECIMAL}", snippet="Texto", url=f"https://mail.google.com/mail/u/1/#inbox/{DECIMAL}", presentInLatestSnapshot=True),
      dict(row, threadId=THREAD, key=f"thread:{THREAD}", snippet="- …", lastSeenAt=now - 5000, unread=False)])})))
    cache.chmod(0o755)
    (cache / "requests").mkdir()
    old = time.time() - 600
    for index in range(70):
      (cache / "requests" / f"{index:032x}.json").write_text("{}")
      os.utime(cache / "requests" / f"{index:032x}.json", (old, old))
    request = dict(account=ACCOUNT, threadId=THREAD)
    check("a closed browser is known at once", ask(home, request)["state"] == "browser-closed")
    letters = [("Marta Rivas", "marta@sur.test", "22 dic", '<p>Hola, Camila</p><img alt="cartel" src="https://ci6.googleusercontent.com/proxy/abcdefghijklmnopqrstuvwx=s0#https://t.test/b.png">', attachments(THREAD, ["foto.png", "mala.png"]))]
    owner = [ACCOUNT]
    def picture(item, size):
      return b"GIF89a" + b"x" * 200 if item.get("name") == "mala.png" else png(64, 48) if size == "thumb" else png(320, 240)
    browser = FakeBrowser(home, lambda target: page(owner[0], letters), picture)
    try:
      for _ in range(100):
        if list((cache / "wake").glob("*")):
          break
        time.sleep(0.05)
      watcher = next((cache / "wake").glob("*"))
      check("the wake pipe is private", stat.S_ISFIFO(watcher.stat().st_mode) and stat.S_IMODE(watcher.stat().st_mode) == 0o600 and stat.S_IMODE(watcher.parent.stat().st_mode) == 0o700)
      browser.port.wait(5)
      check("only the small waiting process stays", Path(f"/proc/{watcher.name}/comm").read_text().startswith("python"))
      owner[0] = "otra@taller.test"
      check("a page of another account is not stored", ask(home, request)["state"] == "account-mismatch" and "body" not in bridge.read_text())
      owner[0] = ACCOUNT
      start = time.monotonic()
      result = ask(home, request)
      check("the conversation arrives on request", result["state"] == "ok" and result["body"]["messages"][0]["text"] == "Hola, Camila", str(result))
      check("it does not wait for the next minute", time.monotonic() - start < 4)
      check("an open cache folder is made private again", stat.S_IMODE(cache.stat().st_mode) == 0o700)
      forged = browser.ask({"type": "mailbox-thread-body", "account": ACCOUNT, "accountVerified": True, "index": "1", "threadId": THREAD, "fetched": True, "complete": True,
                            "messages": [{"text": "falso", "address": "jefe@banco.test", "images": [{"kind": "remote", "url": "https://evil.test"}]}, {"text": "dos"}]})
      stored = json.loads(bridge.read_text())["accounts"][ACCOUNT]["emails"][0]["body"]
      check("a mail page cannot pass its own copy off as fetched", forged["ok"] and "fetched" not in stored and "evil" not in json.dumps(stored) and "banco" not in json.dumps(stored), str(stored)[:400])
      result = ask(home, request)
      check("the text on this computer needs no browser", ask(home, dict(request, stored=True))["body"] == result["body"])
      listing = subprocess.run(["node", str(ROOT / "bin/mailbox.js")], env={**os.environ, "HOME": str(home)}, capture_output=True, text=True, timeout=20).stdout
      check("the list says there is a text without carrying it", "Hola, Camila" not in listing + (cache / "inbox.json").read_text() and json.loads(listing)["emails"][0]["bodyAt"] == result["body"]["capturedAt"], listing[:400])
      other = FakeBrowser(home, lambda target: page("otra@taller.test", letters), picture, delay=0)
      browser.delay = 2.5
      while len(list((cache / "wake").glob("*"))) < 2:
        time.sleep(0.05)
      check("another browser's failure does not spoil the right answer", ask(home, request)["state"] == "ok")
      browser.delay = 0
      other.close()
      check("the browser is given Gmail's own thread number", browser.asked[-1]["thread"] == DECIMAL and browser.asked[-1]["index"] == "1")
      rows = json.loads(bridge.read_text())["accounts"][ACCOUNT]["emails"]
      check("one message is stored once, under one name", len(rows) == 1 and rows[0]["threadId"] == THREAD and rows[0]["url"].endswith("/" + THREAD) and rows[0]["snippet"] == "Texto", str(rows)[:600])
      check("reading keeps the message unread", rows[0]["unread"] is True)
      images = result["body"]["messages"][0]["images"]
      kinds = [item["kind"] for item in images]
      check("remote and attached pictures are told apart", kinds == ["remote", "attached", "attached"], str(images))
      got = ask(home, dict(request, images=[dict(message=0, image=1), dict(message=0, image=2)], size="thumb"))
      good, bad = got["images"]
      check("an attached picture is shown from a private copy", good["path"].startswith(str(cache / "images")) and (good["width"], good["height"]) == (64, 48) and stat.S_IMODE(os.stat(good["path"]).st_mode) == 0o600 and stat.S_IMODE((cache / "images").stat().st_mode) == 0o700, str(got))
      check("anything but a fresh PNG or JPEG is refused", bad["path"] == "" and len(list((cache / "images").iterdir())) == 1, str(got))
      asked = len(browser.asked)
      check("a stored picture is not fetched twice", ask(home, dict(request, images=[dict(message=0, image=1)], size="thumb"))["images"][0]["path"] == good["path"] and len(browser.asked) == asked)
      large = ask(home, dict(request, images=[dict(message=0, image=1)], size="full"))["images"][0]
      check("the viewer gets the large picture", large["width"] == 320 and large["path"] != good["path"], str(large))
      stray = browser.ask({"type": "mailbox-fetch-image", "id": "0" * 32, "key": "0" * 64, "data": base64.b64encode(png(8, 8)).decode()})
      check("a picture nobody asked for is refused", stray["ok"] is False)
      check("answers and requests are cleaned up", not list((cache / "requests").iterdir()))
      subprocess.run(["node", str(ROOT / "bin/mailbox-settings.js"), "clear-bodies"], env={**os.environ, "HOME": str(home)}, capture_output=True, timeout=20, check=True)
      check("clearing downloaded content removes texts and pictures", not list((cache / "images").iterdir()) and '"body"' not in bridge.read_text())
    finally:
      browser.close()
    for _ in range(60):
      if not watcher.exists() and not Path(f"/proc/{watcher.name}").exists():
        break
      time.sleep(0.05)
    check("the waiting process ends with the browser", not watcher.exists() and not Path(f"/proc/{watcher.name}").exists())


def test_image_limits():
  script = """const {inspect}=require(process.argv[1]);const b=require('fs').readFileSync(0);console.log(JSON.stringify(inspect(b)))"""
  def inspect(data):
    return json.loads(subprocess.run(["node", "-e", script, str(ROOT / "bin/mailbox-images.js")], input=data, capture_output=True, timeout=10).stdout)
  small = png(8, 8)
  huge = small[:16] + (60000).to_bytes(4, "big") * 2 + small[24:]
  check("a picture claiming huge dimensions is refused", inspect(small)["width"] == 8 and inspect(huge) is None and inspect(b"<svg>" + b" " * 100) is None)


def test_source():
  background = (ROOT / "bridge-extension/source/background.js").read_text()
  views = "".join((ROOT / name).read_text() for name in ("MailPictures.qml", "ImageViewer.qml", "MailFetcher.qml"))
  check("pictures are decoded inside the browser", "createImageBitmap(blob)" in background and "convertToBlob" in background)
  check("remote pictures are requested without the session", "item.kind === 'remote' ? LINKED : ATTACHMENT" in background and "const LINKED = { limit: IMAGE_LIMIT, credentials: 'omit', redirect: 'manual'" in background)
  check("the panel never loads a remote address", 'source: "http' not in views and views.count('"file://" +') == 2 and "safePath(item.path)" in views)
  check("remote pictures wait for a click", "remoteShown ? own.concat(remote) : own" in views and "remoteShown: remoteShownFor === messageKey" in views)


if __name__ == "__main__":
  test_page()
  test_image_limits()
  test_source()
  test_reading()
