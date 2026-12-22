#!/bin/sh
# Run a command inside a throwaway headless Wayfire that loads the window-capture plugin.
# Usage: run-headless.sh <plugin.so|none> <command> [args...]
# Env: PLUGINS_OVERRIDE (base plugin list), XWAYLAND=true (start Xwayland), HEADLESS_OUTPUTS.
# The command gets WAYLAND_DISPLAY, XDG_RUNTIME_DIR, WAYFIRE_SOCKET and TEST_APP_PID.
# Nothing touches the live session: own HOME, runtime dir, D-Bus and render node.
set -eu
if [ "$1" = none ]; then so=; else so=$(realpath "$1"); fi; shift
here=$(dirname "$(realpath "$0")")
rt=$(mktemp -d /tmp/wcrt.XXXX); chmod 700 "$rt"
home="$rt/home"; mkdir -p "$home/.config"
cat > "$rt/wayfire.ini" <<INI
[core]
plugins = ${PLUGINS_OVERRIDE:-ipc ipc-rules ext-toplevel wm-actions vswitch} $so
xwayland = ${XWAYLAND:-false}
[input]
xkb_layout = us
INI
cleanup() {
    [ -n "${app_pid:-}" ] && kill "$app_pid" 2>/dev/null || true
    [ -n "${wf_pid:-}" ] && kill "$wf_pid" 2>/dev/null || true
    wait 2>/dev/null || true
    rm -rf "$rt"
}
trap cleanup EXIT INT TERM
export HOME="$home" XDG_RUNTIME_DIR="$rt" XDG_CONFIG_HOME="$home/.config"
export WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=${HEADLESS_OUTPUTS:-1} WLR_RENDER_DRM_DEVICE=/dev/dri/renderD129 WLR_LIBINPUT_NO_DEVICES=1
export XDG_CURRENT_DESKTOP=wayfire:wlroots
unset WAYLAND_DISPLAY DISPLAY WAYFIRE_SOCKET
export _WAYFIRE_SOCKET="$rt/wf.sock"
WAYFIRE_SOCKET="$rt/wf.sock" wayfire -c "$rt/wayfire.ini" >"$rt/wayfire.log" 2>&1 &
wf_pid=$!
i=0
while [ ! -S "$rt/wf.sock" ] || ! ls "$rt"/wayland-* >/dev/null 2>&1; do
    i=$((i+1)); [ $i -gt 100 ] && { echo "wayfire did not start"; tail -20 "$rt/wayfire.log"; exit 1; }
    kill -0 $wf_pid 2>/dev/null || { echo "wayfire died"; tail -20 "$rt/wayfire.log"; exit 1; }
    sleep 0.1
done
export WAYLAND_DISPLAY=$(basename "$(ls "$rt"/wayland-* | grep -v lock | head -1)")
export WAYFIRE_SOCKET="$rt/wf.sock"
GSK_RENDERER=cairo GDK_BACKEND=wayland python3 -I "$here/test-app.py" >"$rt/app.log" 2>&1 &
app_pid=$!; export TEST_APP_PID=$app_pid
i=0
until python3 -I "$here/wf-ipc.py" window-rules/list-views 2>/dev/null | grep -q '"app-id": "wc.test"'; do
    i=$((i+1)); [ $i -gt 100 ] && { echo "test window never mapped"; tail -5 "$rt/app.log"; exit 1; }
    sleep 0.1
done
sleep 0.3
status=0
"$@" || status=$?
kill -0 $wf_pid 2>/dev/null && echo "WAYFIRE_ALIVE" || { echo "WAYFIRE_DEAD"; tail -30 "$rt/wayfire.log"; status=1; }
# Clean shutdown is part of the contract (plugin fini runs on logout too).
kill "$app_pid" 2>/dev/null || true
kill "$wf_pid" 2>/dev/null || true
i=0
while kill -0 "$wf_pid" 2>/dev/null; do
    i=$((i+1))
    if [ $i -gt 30 ]; then
        echo "WAYFIRE_HUNG_ON_SHUTDOWN"; kill -9 "$wf_pid" 2>/dev/null; status=1; break
    fi
    sleep 0.1
done
if grep -Eq 'double free|corruption|Segmentation|Aborted|terminate called' "$rt/wayfire.log"; then
    echo "WAYFIRE_CRASHED:"; grep -E 'double free|corruption|Segmentation|Aborted|terminate called' "$rt/wayfire.log" | head -3
    status=1
fi
wf_pid=; app_pid=
[ -n "${KEEP_LOG:-}" ] && cp "$rt/wayfire.log" "$KEEP_LOG"
exit $status
