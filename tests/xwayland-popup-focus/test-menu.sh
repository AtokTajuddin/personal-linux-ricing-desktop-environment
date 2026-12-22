#!/bin/sh
# Runs inside run-headless.sh (XWAYLAND=true, stipc loaded).
# Scenario = the Zoom bug: a native Wayland app (the shared window) has focus,
# the user clicks Zoom's override-redirect toolbar, Zoom opens its menu and
# focuses it. Without a fix wlroots refuses that cross-app focus change and the
# menu closes instantly.
# EXPECT=open   -> menu must stay open, then close when the user clicks the app again
# EXPECT=closed -> menu must close by itself (reproduces the bug)
set -eu
here=$(dirname "$(realpath "$0")")
ipc() { python3 -I "$here/../window-capture/wf-ipc.py" "$@"; }
out=$(mktemp)
trap 'kill $fz_pid 2>/dev/null || true; rm -f "$out"' EXIT

DISPLAY=$(ipc stipc/get_xwayland_display '{}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["display"])')
export DISPLAY
"$FAKE_ZOOM" >"$out" 2>"${FZ_ERR:-/dev/null}" &
fz_pid=$!

i=0
until ipc window-rules/list-views '{}' | grep -q '"title": "fake-zoom-main"'; do
    i=$((i+1)); [ $i -gt 100 ] && { echo "FAIL: fake-zoom never mapped"; cat "$out"; exit 1; }
    sleep 0.1
done
grep -q READY "$out" || { echo "FAIL: fake-zoom not ready"; cat "$out"; exit 1; }

click() {
    ipc stipc/move_cursor "{\"x\": $1, \"y\": $2}" >/dev/null
    sleep 0.1
    ipc stipc/feed_button '{"combo": "BTN_LEFT", "mode": "full"}' >/dev/null
}
focused_app() {
    ipc window-rules/get-focused-view '{}' | python3 -c '
import json,sys
d=json.load(sys.stdin).get("info") or {}
print(d.get("app-id"), d.get("title"))'
}
app_center=$(ipc window-rules/list-views '{}' | python3 -c '
import json,sys
for v in json.load(sys.stdin):
    if v["app-id"] == "wc.test":
        g=v["geometry"]; print(int(g["x"]+g["width"]/2), int(g["y"]+g["height"]/2))')

# 1. The shared app (native Wayland) has keyboard focus.
click $app_center
sleep 0.3
case "$(focused_app)" in
    "wc.test "*) echo "native app focused";;
    *) echo "FAIL: native app not focused: $(focused_app)"; exit 1;;
esac

# 2. Click Zoom's toolbar (centre of 1000,650 250x50) -> menu opens.
click 1125 675
sleep 2.5
cat "$out" | sed 's/^/  fake-zoom: /'

case "${EXPECT:-open}" in
closed)
    grep -q MENU_CLOSED_BY_FOCUS_LOSS "$out" || { echo "FAIL: bug not reproduced"; exit 1; }
    echo "PASS: bug reproduced (menu closed by itself)"
    ;;
open)
    grep -q MENU_STAYED_OPEN "$out" || { echo "FAIL: menu did not stay open"; exit 1; }
    if grep -q MENU_CLOSED_BY_FOCUS_LOSS "$out"; then echo "FAIL: menu closed early"; exit 1; fi
    echo "focus after toolbar click: $(focused_app)"
    # 3. Clicking back into the shared app must close the menu and refocus the app.
    click $app_center
    sleep 0.5
    grep -q MENU_CLOSED_BY_FOCUS_LOSS "$out" || { echo "FAIL: menu stuck open after clicking elsewhere"; exit 1; }
    case "$(focused_app)" in
        "wc.test "*) ;;
        *) echo "FAIL: focus not back on app: $(focused_app)"; exit 1;;
    esac
    echo "PASS: menu stays open, closes on outside click, focus returns"
    ;;
esac
