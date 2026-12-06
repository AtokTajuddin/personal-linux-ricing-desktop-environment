#!/usr/bin/env python3
"""Helper for the altTab DMS plugin.

  helper.py serve      long-running mode used by the plugin; one command per stdin line:
                         list        -> "list <json>"  (Wayfire windows, most recent first)
                         focus ID    -> restore, raise and focus Wayfire view ID
                         watch       -> "released" once no Alt key is held
                                        ("nokbd": no readable keyboard, "timeout": 60 s)
                         unwatch     -> stop a running watch
  helper.py alt-held   exit 0 once Alt is released (2 no keyboard, 3 timeout)
  helper.py list       print the window list once
  helper.py focus ID   focus a view once

Alt state is read from evdev (needs the 'input' group) because the overlay's own keyboard
focus can miss a quick release. Keyboards are picked from sysfs capabilities first, so
slow-to-open devices (audio jacks, HDMI audio) are never touched. The window commands
use Wayfire's IPC socket ($WAYFIRE_SOCKET, ipc + ipc-rules plugins): Wayfire ignores
foreign-toplevel activation, and its last-focus timestamps give the real MRU order.
"""
import array
import fcntl
import glob
import json
import os
import socket
import struct
import sys
import threading
import time

KEY_LEFTALT, KEY_RIGHTALT, KEY_A = 56, 100, 30
NBYTES = 96  # KEY_MAX / 8, rounded up
POLL = 0.008


# ---------------------------------------------------------------- evdev
def ioc_read(nr, size):
    return (2 << 30) | (size << 16) | (ord("E") << 8) | nr


def bit(buf, n):
    return (buf[n // 8] >> (n % 8)) & 1


def sysfs_has_keys(event, *keys):
    """Read the key capability bitmap from sysfs without opening the device."""
    try:
        with open(f"/sys/class/input/{event}/device/capabilities/key") as f:
            words = f.read().split()
    except OSError:
        return False
    words.reverse()  # least significant word first; each word is one unsigned long
    for k in keys:
        w, b = divmod(k, 64)
        if w >= len(words) or not (int(words[w], 16) >> b) & 1:
            return False
    return True


def keyboards():
    fds = []
    for path in glob.glob("/dev/input/event*"):
        if not sysfs_has_keys(os.path.basename(path), KEY_LEFTALT, KEY_A):
            continue
        try:
            fds.append(os.open(path, os.O_RDONLY | os.O_NONBLOCK))
        except OSError:
            continue
    return fds


def alt_held(fds):
    state = array.array("B", bytes(NBYTES))
    for fd in fds:
        try:
            fcntl.ioctl(fd, ioc_read(0x18, NBYTES), state)  # EVIOCGKEY
        except OSError:
            continue
        if bit(state, KEY_LEFTALT) or bit(state, KEY_RIGHTALT):
            return True
    return False


def wait_alt_release(stop=None):
    fds = keyboards()
    if not fds:
        return "nokbd"
    try:
        deadline = time.monotonic() + 60
        while alt_held(fds):
            if stop is not None and stop.is_set():
                return "stopped"
            if time.monotonic() > deadline:
                return "timeout"
            time.sleep(POLL)
        return "released"
    finally:
        for fd in fds:
            os.close(fd)


# ---------------------------------------------------------------- Wayfire IPC
def wayfire(method, data=None):
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(2)
    try:
        sock.connect(os.environ["WAYFIRE_SOCKET"])
        msg = json.dumps({"method": method, "data": data or {}}).encode()
        sock.sendall(struct.pack("<I", len(msg)) + msg)

        def read(n):
            buf = b""
            while len(buf) < n:
                chunk = sock.recv(n - len(buf))
                if not chunk:
                    raise ConnectionError("wayfire closed the socket")
                buf += chunk
            return buf

        size = struct.unpack("<I", read(4))[0]
        return json.loads(read(size))
    finally:
        sock.close()


def window_list():
    views = [
        v for v in wayfire("window-rules/list-views")
        if v.get("type") == "toplevel" and v.get("mapped") and v.get("focusable", True)
        and v.get("role") == "toplevel" and v.get("layer") == "workspace"
    ]
    views.sort(key=lambda v: v.get("last-focus-timestamp", 0), reverse=True)
    return [{
        "id": v["id"],
        "appId": v.get("app-id") or "",
        "title": v.get("title") or "",
        "minimized": bool(v.get("minimized")),
    } for v in views]


def focus(view_id):
    wayfire("window-rules/focus-view", {"id": int(view_id)})


# ---------------------------------------------------------------- serve mode
def serve():
    lock = threading.Lock()
    watch = {"thread": None, "stop": None}

    def emit(line):
        with lock:
            sys.stdout.write(line + "\n")
            sys.stdout.flush()

    def run_watch(stop):
        result = wait_alt_release(stop)
        if result != "stopped":
            emit(result)

    def stop_watch():
        if watch["stop"] is not None:
            watch["stop"].set()
        watch["thread"] = watch["stop"] = None

    for raw in sys.stdin:
        cmd, _, arg = raw.strip().partition(" ")
        try:
            if cmd == "list":
                emit("list " + json.dumps(window_list()))
            elif cmd == "focus":
                focus(arg)
            elif cmd == "watch":
                stop_watch()
                stop = threading.Event()
                t = threading.Thread(target=run_watch, args=(stop,), daemon=True)
                watch["thread"], watch["stop"] = t, stop
                t.start()
            elif cmd == "unwatch":
                stop_watch()
        except (OSError, KeyError, ValueError, ConnectionError) as e:
            if cmd == "list":
                emit("list null")
            print(f"altTab helper: {cmd}: {e}", file=sys.stderr, flush=True)
    stop_watch()
    return 0


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        if cmd == "serve":
            return serve()
        if cmd == "alt-held":
            return {"released": 0, "nokbd": 2, "timeout": 3}[wait_alt_release()]
        if cmd == "list":
            print(json.dumps(window_list()))
            return 0
        if cmd == "focus" and len(sys.argv) > 2:
            focus(sys.argv[2])
            return 0
    except (OSError, KeyError, ValueError, ConnectionError) as e:
        print(f"altTab helper: {e}", file=sys.stderr)
        return 1
    print(__doc__, file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main())
