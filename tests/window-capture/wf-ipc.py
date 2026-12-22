#!/usr/bin/env python3
"""Call one Wayfire IPC method: wf-ipc.py <method> [json-data]."""
import json, os, socket, struct, sys

sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
sock.connect(os.environ["WAYFIRE_SOCKET"])
msg = json.dumps({"method": sys.argv[1],
                  "data": json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}}).encode()
sock.sendall(struct.pack("<I", len(msg)) + msg)
n = struct.unpack("<I", sock.recv(4))[0]
buf = b""
while len(buf) < n:
    buf += sock.recv(n - len(buf))
print(json.dumps(json.loads(buf), indent=1))
