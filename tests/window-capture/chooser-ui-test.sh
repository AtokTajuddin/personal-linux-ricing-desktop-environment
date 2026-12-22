#!/bin/sh
# Task 3 UI smoke test, run inside run-headless.sh: the dialog opens, lists the
# test window with its title, and returns the label of the auto-selected row.
set -u
CH=$(dirname "$0")/../../home/.local/bin/xdpw-chooser
labels='Monitor: HEADLESS-1 Headless output 1
Monitor: HEADLESS-2 Headless output 2
Window: wc-test (abc123)
Window: Some (odd) title (def456)'
shot=${CHOOSER_SHOT:-}
out=$(printf '%s\n' "$labels" | XDPW_CHOOSER_AUTOSELECT=0 XDPW_CHOOSER_AUTODELAY=2500 python3 -I "$CH" 2>/tmp/wc-chooser-err.$$ &
      pid=$!; sleep 1.5; [ -n "$shot" ] && grim "$shot"; wait $pid)
cat /tmp/wc-chooser-err.$$ | grep -v '^$' | head -5; rm -f /tmp/wc-chooser-err.$$
[ "$out" = "Window: wc-test (abc123)" ] && echo "PASS dialog returns window label" || { echo "FAIL dialog output: '$out'"; exit 1; }
