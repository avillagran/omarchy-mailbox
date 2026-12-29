"""A stand-in for the browser extension: it speaks to the real native host and
answers with made-up Gmail pages and pictures. Nothing here uses the network."""
import base64
import json
import os
import struct
import subprocess
import threading
import time
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "bin/mailbox-bridge-host.js"


def frame(message):
  encoded = json.dumps(message).encode()
  return struct.pack("<I", len(encoded)) + encoded


def png(width, height, color=(90, 140, 220)):
  rows = b"".join(b"\0" + b"".join(bytes(min(255, c * (x + y) * 2 // (width + height)) for c in color) for x in range(width)) for y in range(height))
  def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
  return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def page(account, letters):
  """Gmail's print page as it really is: rows and cells are left open."""
  tables = "".join(f'''<hr><table width=100% cellpadding=0 class="message"><tr><td><font size=-1><b>{name} </b>&lt;{address}&gt;</font><td align=right><font size=-1>{date}</font><tr><td colspan=2><font size=-1 class="recipient"><div>Para: {account}</div></font><tr><td colspan=2><table width=100%><tr><td><div style="overflow: hidden;"><font size=-1>{body}</font></div>{files}</table></table>''' for name, address, date, body, files in letters)
  return f'''<!DOCTYPE html><html><head><style>b{{}}</style><title>x</title><body><div class="bodycontainer"><table><tr><td><img src="https://ci3.googleusercontent.com/meips/LOGOLOGOLOGOLOGOLOGO" class="logo"><td><b>Someone &lt;{account}&gt;</b></td></tr></table><hr><div class="maincontent"><table><tr><td><b>Subject</b><br>{len(letters)}</table>{tables}</div></div></body>'''


def attachments(th, names):
  link = lambda at, show: f"?ui=2&amp;ik=0&amp;view=att&amp;th={th}&amp;attid=0.{at}&amp;disp={show}&amp;realattid=f_{at}&amp;safe=1&amp;zw"
  rows = "".join(f'''<tr><td><table><tr><td><a href="{link(at, "inline")}"><img class=thi src="{link(at, "thd")}"></a><td width=7><td><b>{name}</b><br/>6K </table>''' for at, name in enumerate(names, 1))
  return f'<br clear=all><table class="att"><tr><td colspan=2><b>{len(names)} files</b>{rows}</table>'


class FakeBrowser:
  def __init__(self, home, html, picture=lambda item, size: png(64, 48), delay=0):
    self.env = {**os.environ, "HOME": str(home)}
    self.html, self.picture, self.asked, self.delay = html, picture, [], delay
    self.port = subprocess.Popen(["node", str(HOST)], env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    self.port.stdin.write(frame({"type": "mailbox-watch"}))
    self.port.stdin.flush()
    threading.Thread(target=self.listen, daemon=True).start()

  def ask(self, message):
    result = subprocess.run(["node", str(HOST)], env=self.env, input=frame(message), capture_output=True, timeout=20)
    return json.loads(result.stdout[4:])

  def listen(self):
    while True:
      head = self.port.stdout.read(4)
      if len(head) < 4:
        return
      if json.loads(self.port.stdout.read(struct.unpack("<I", head)[0]))["type"] == "mailbox-wake":
        self.answer()

  def answer(self):
    for target in self.ask({"type": "mailbox-fetch-next"}).get("targets", []):
      self.asked.append(target)
      time.sleep(self.delay)
      if target["kind"] == "thread":
        self.ask({"type": "mailbox-fetch-result", "id": target["id"], "state": "ok", "html": self.html(target)})
        continue
      saved = [self.ask({"type": "mailbox-fetch-image", "id": target["id"], "key": item["key"], "data": base64.b64encode(self.picture(item, target["size"])).decode()}) for item in target["items"]]
      self.ask({"type": "mailbox-fetch-result", "id": target["id"], "state": "ok" if any(item["ok"] for item in saved) else "failed"})

  def close(self):
    self.port.stdin.close()
    self.port.stdout.close()
