#!/bin/sh
# Runs inside run.sh. "state" is the plugin's own JSON: shown, index, keyboard, external, mode.
set -u
fail=0
st() { dms ipc call displayMode state 2>/dev/null; }
call() { dms ipc call displayMode "$@" >/dev/null 2>&1; }
has() { # has <label> <expected substring> [actual]
    a=${3-$(st)}
    case "$a" in *"$2"*) echo "ok   $1" ;; *) echo "FAIL $1: got '$a'"; fail=1 ;; esac
}
none() { # none <label> <actual>: actual must be empty
    if [ -z "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2'"; fail=1; fi
}
applied() { tr '\n' ' ' 2>/dev/null < "$STUB_STATE/applied"; }
fixture() { echo "$1" > "$STUB_STATE/current"; }
reset() { call close; sleep 0.3; rm -f "$STUB_STATE/applied"; }

# a) no monitor: the panel opens, says so, and choosing does nothing
fixture '{"external": null, "mode": "internal"}'
call next; sleep 0.5
has "a: Super+P opens the panel" '"shown":true'
[ -n "${SHOT_DIR:-}" ] && grim "$SHOT_DIR/panel-no-monitor.png"
has "a: no monitor is reported" '"external":null'
call apply; sleep 1.5
none "a: choosing without a monitor applies nothing" "$(applied)"
has "a: panel stays open to show the message" '"shown":true'
reset

# b) extend -> Super+P, Super+P, Enter = "Hanya layar kedua"
fixture '{"external": "HDMI-A-1", "mode": "extend"}'
call next; sleep 0.5
has "b: opens on the active mode (extend = index 2)" '"index":2'
has "b: Super+P takes the keyboard" '"keyboard":"exclusive"'
call next; sleep 0.2
has "b: Super+P again moves to external only" '"index":3'
[ -n "${SHOT_DIR:-}" ] && grim "$SHOT_DIR/panel-monitor.png"
call next; sleep 0.2
has "b: wraps around to laptop only" '"index":0'
call next; call next; call next; sleep 0.2
call apply; sleep 0.3
has "b: the panel closes before applying" '"shown":false'
sleep 1.5
has "b: exactly one apply of external" "external " "$(applied)"
reset

# c) double Enter while the first apply still runs
fixture '{"external": "HDMI-A-1", "mode": "internal"}'
call next; sleep 0.5; call next; call next; sleep 0.2   # internal -> mirror -> extend
call apply; call open; sleep 0.3; call apply; sleep 2.5
has "c: double Enter applies once" "extend " "$(applied)"
reset

# d) hotplug: shown without taking the keyboard, closes by itself after 8 s
fixture '{"external": "HDMI-A-1", "mode": "extend"}'
call open hotplug; sleep 0.5
has "d: hotplug shows the panel" '"shown":true'
has "d: hotplug leaves the keyboard alone" '"keyboard":"none"'
sleep 9
has "d: hotplug panel closes by itself" '"shown":false'
none "d: hotplug applies nothing" "$(applied)"
reset

# e) open, then close: nothing applied
call next; sleep 0.4; call close; sleep 0.3
has "e: close hides the panel" '"shown":false'
none "e: close applies nothing" "$(applied)"

# f) cast button: closes the panel and starts display-cast
call next; sleep 0.4; call cast; sleep 1.5
has "f: cast closes the panel" '"shown":false'
if [ -s "$HOME/gnd.log" ]; then echo "ok   f: cast starts gnome-network-displays"; else echo "FAIL f: gnome-network-displays not started"; fail=1; fi

# h) hotplug panel: the pointer passes over it and leaves -> it still closes by itself
wf() { python3 -I - "$@" <<'PYEOF'
import json, os, socket, struct, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.connect(os.environ["WAYFIRE_SOCKET"])
m = json.dumps({"method": sys.argv[1], "data": json.loads(sys.argv[2])}).encode()
s.sendall(struct.pack("<I", len(m)) + m); n = struct.unpack("<I", s.recv(4))[0]; s.recv(n)
PYEOF
}
fixture '{"external": "HDMI-A-1", "mode": "extend"}'
wf stipc/move_cursor '{"x": 5, "y": 5}'
call open hotplug; sleep 0.6
wf stipc/move_cursor '{"x": 640, "y": 360}'; sleep 4
wf stipc/move_cursor '{"x": 650, "y": 370}'; sleep 4
wf stipc/move_cursor '{"x": 640, "y": 360}'; sleep 1.5
has "h: moving the pointer over it keeps it open past 8 s" '"shown":true'
sleep 9
has "h: pointer resting on it: closes by itself" '"shown":false'
reset

# i) the real keyboard path: Super+P through the Wayfire binding, then keys into the panel
key() { wf stipc/feed_key "{\"key\": \"$1\", \"state\": true}"; wf stipc/feed_key "{\"key\": \"$1\", \"state\": false}"; }
superp() { wf stipc/feed_key '{"key": "KEY_LEFTMETA", "state": true}'; key KEY_P; wf stipc/feed_key '{"key": "KEY_LEFTMETA", "state": false}'; }
fixture '{"external": "HDMI-A-1", "mode": "extend"}'
superp; sleep 0.8
has "i: Super+P key opens the panel on the active mode" '"index":2'
superp; sleep 0.4
has "i: Super+P key again moves exactly one card" '"index":3'
key KEY_ESC; sleep 0.4
has "i: Esc closes the panel" '"shown":false'
none "i: Esc applies nothing" "$(applied)"
superp; sleep 0.8; key KEY_LEFT; sleep 0.2; key KEY_ENTER; sleep 1.8
has "i: Left + Enter applies duplicate" "mirror " "$(applied)"
reset

# g) display-mode missing (failed to start): Super+P must not be dead for the rest of the session
mv "$HOME/.local/bin/display-mode" "$HOME/dm.away"
call next; sleep 0.8; call next; sleep 0.8
has "g: display-mode missing: panel still opens" '"shown":true'
call close; sleep 0.3
mv "$HOME/dm.away" "$HOME/.local/bin/display-mode"
fixture '{"external": "HDMI-A-1", "mode": "extend"}'
call next; sleep 0.6
has "g: back to normal once display-mode is there" '"external":"HDMI-A-1"'
call close
exit $fail
