#!/bin/sh
# Task 3: chooser logic (no display) + protocol behaviour.
set -u
CH=${CHOOSER:-$(dirname "$0")/../../home/.local/bin/xdpw-chooser}
rc=0
python3 -I "$CH" --self-test || rc=1
out=$(printf 'Monitor: eDP-2 BOE 0x0A9B (eDP-2)\n' | env -u WAYLAND_DISPLAY -u DISPLAY python3 -I "$CH")
[ "$out" = "Monitor: eDP-2 BOE 0x0A9B (eDP-2)" ] && echo "PASS single monitor without UI" || { echo "FAIL single monitor: '$out'"; rc=1; }
out=$(printf '' | python3 -I "$CH")
[ -z "$out" ] && echo "PASS empty input -> nothing" || { echo "FAIL empty input"; rc=1; }
exit $rc
