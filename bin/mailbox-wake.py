#!/usr/bin/env python3
"""Tell the browser extension that the panel asked for a message.

Started through the Native Messaging host, it inherits the browser's pipes and
sleeps until someone writes to a private FIFO, so opening a message does not
wait for the next minute's check. It carries no data, only "look now", and ends
when the browser closes the connection.
"""
import json
import os
import select
import signal
import stat
import struct
import sys


def main():
    os.umask(0o077)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    cache = os.path.join(os.path.expanduser('~'), '.cache', 'omarchy', 'mailbox')
    folder = os.path.join(cache, 'wake')
    os.makedirs(folder, exist_ok=True)
    for place in (cache, folder):
        info = os.lstat(place)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
            raise SystemExit('Unsafe wake directory')
        if info.st_mode & 0o077:
            os.chmod(place, 0o700)
    path = os.path.join(folder, str(os.getpid()))
    try:
        if stat.S_ISFIFO(os.lstat(path).st_mode):
            os.unlink(path)
    except FileNotFoundError:
        pass
    os.mkfifo(path, 0o600)
    try:
        fifo = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
        # Our own writer keeps the FIFO open, so the wait below really sleeps.
        os.open(path, os.O_WRONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
        message = json.dumps({'type': 'mailbox-wake'}).encode()
        frame = struct.pack('<I', len(message)) + message
        while True:
            ready, _, _ = select.select([0, fifo], [], [])
            if 0 in ready and not os.read(0, 4096):
                return
            if fifo in ready:
                os.read(fifo, 4096)
                os.write(1, frame)
    except (BrokenPipeError, KeyboardInterrupt):
        return
    finally:
        os.unlink(path)


if __name__ == '__main__':
    sys.exit(main())
