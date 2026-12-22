#!/bin/sh
# Super+P panel test: a throwaway headless Wayfire + DMS (own HOME, runtime dir and D-Bus)
# with the displayMode plugin from this repo and a stub display-mode, then scenarios.sh.
# Nothing touches the live session. Usage: sh tests/display-mode-panel/run.sh
set -eu
here=$(dirname "$(realpath "$0")")
repo=$(realpath "$here/../..")
rt=$(mktemp -d /tmp/dmprt.XXXX); chmod 700 "$rt"
home="$rt/home"; mkdir -p "$home/.config/dms/plugins" "$home/.local/bin"
cp -r "$repo/home/.config/dms/plugins/displayMode" "$home/.config/dms/plugins/" 2>/dev/null || true
[ -f "$HOME/.config/dms/settings.json" ] && cp "$HOME/.config/dms/settings.json" "$home/.config/dms/"
echo '{"displayMode": {"enabled": true}}' > "$home/.config/dms/plugin_settings.json"
cp "$here/stub-display-mode" "$home/.local/bin/display-mode"
cp "$repo/home/.local/bin/display-cast" "$home/.local/bin/display-cast" 2>/dev/null || true
mkdir -p "$rt/sysbin"   # stands in for /usr/bin; ~/.local/bin is NOT on PATH (like dms run)
# shellcheck disable=SC2016  # expanded by the stub
printf '#!/bin/sh\necho "$*" >> "$HOME/gnd.log"\n' > "$rt/sysbin/gnome-network-displays"
chmod +x "$home/.local/bin/"* "$rt/sysbin/"*
cat > "$rt/wayfire.ini" <<INI
[core]
plugins = ipc ipc-rules stipc command
xwayland = false
[command]
binding_display = <super> KEY_P
command_display = dms ipc call displayMode next
[input]
xkb_layout = us
INI
# shellcheck disable=SC2317  # called by the trap
cleanup() {
    if [ -n "${dms_pid:-}" ]; then kill "$dms_pid" 2>/dev/null; fi
    if [ -n "${wf_pid:-}" ]; then kill "$wf_pid" 2>/dev/null; fi
    sleep 0.5
    # anything still running with this HOME (qs, dms backend) belongs to the test
    for p in /proc/[0-9]*; do
        tr '\0' '\n' 2>/dev/null < "$p/environ" | grep -qx "HOME=$home" && kill "${p#/proc/}" 2>/dev/null
    done
    wait 2>/dev/null || true
    chmod -R u+w "$rt" 2>/dev/null; rm -rf "$rt"
}
trap cleanup EXIT INT TERM
export HOME="$home" XDG_RUNTIME_DIR="$rt" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" PATH="$rt/sysbin:$PATH" STUB_STATE="$rt/stub"
export WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDER_DRM_DEVICE=/dev/dri/renderD129 WLR_LIBINPUT_NO_DEVICES=1
export XDG_CURRENT_DESKTOP=wayfire:wlroots
unset WAYLAND_DISPLAY DISPLAY WAYFIRE_SOCKET DBUS_SESSION_BUS_ADDRESS
export _WAYFIRE_SOCKET="$rt/wf.sock"
mkdir -p "$STUB_STATE"; echo '{"external": null, "mode": "internal"}' > "$STUB_STATE/current"
WAYFIRE_SOCKET="$rt/wf.sock" wayfire -c "$rt/wayfire.ini" >"$rt/wayfire.log" 2>&1 &
wf_pid=$!
i=0
while [ ! -S "$rt/wf.sock" ] || ! ls "$rt"/wayland-* >/dev/null 2>&1; do
    i=$((i+1)); [ $i -gt 100 ] && { echo "wayfire did not start"; tail -20 "$rt/wayfire.log"; exit 1; }
    sleep 0.1
done
for w in "$rt"/wayland-*; do case "$w" in *.lock) ;; *) WAYLAND_DISPLAY=$(basename "$w") ;; esac; done
export WAYLAND_DISPLAY WAYFIRE_SOCKET="$rt/wf.sock"
dbus-run-session -- dms run >"$rt/dms.log" 2>&1 &
dms_pid=$!
i=0
# no "dms ipc" before the UI is extracted and connected: it extracts too and the two race
until grep -q 'DMSService\] Connected' "$rt/dms.log" 2>/dev/null && dms ipc call --help 2>&1 | grep -q '^ *audio '; do
    i=$((i+1)); [ $i -gt 300 ] && { cp "$rt/dms.log" "${KEEP_LOG:-/dev/null}"; echo "FAIL test DMS never came up"; exit 1; }
    sleep 0.2
done
# guard: we must be talking to the test DMS, not the live one (it has the altTab plugin)
dms ipc call --help 2>&1 | grep -q '^ *altTab ' && { echo "FAIL IPC reached the live DMS"; exit 1; }
i=0
until dms ipc call --help 2>&1 | grep -q '^ *displayMode '; do
    i=$((i+1)); [ $i -gt 50 ] && { echo "FAIL plugin IPC displayMode never came up"; grep -iE 'displayMode|plugin' "$rt/dms.log" | tail -15; exit 1; }
    sleep 0.2
done
status=0
sh "$here/scenarios.sh" || status=$?
[ -n "${KEEP_LOG:-}" ] && cp "$rt/dms.log" "$KEEP_LOG"
grep -iE 'displayMode.*(error|warn)|DisplayMode.qml' "$rt/dms.log" | head -10
exit $status
