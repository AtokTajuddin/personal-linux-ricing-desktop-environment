#!/bin/sh
# Task 2 scenarios, run inside run-headless.sh. Usage: test-capture.sh <scenario>
set -u
C=${CAPTURE_CLIENT:-$HOME/.cache/wc-client/capture-client}
log=$(mktemp)
fail() { echo "FAIL $1"; cat "$log"; exit 1; }
alive() { python3 -I "$(dirname "$0")/wf-ipc.py" window-rules/list-views >/dev/null 2>&1; }
case "$1" in
frames)
    $C wc.test frames 5 >"$log" 2>&1 || fail "client exit"
    [ "$(grep -c '^READY 0' "$log")" -eq 5 ] || fail "expected 5 frames"
    grep '^READY' "$log" | awk '{split($4,a,"="); if (a[2] < 10000) exit 1}' || fail "frames not red"
    echo "PASS frames"; tail -2 "$log" ;;
two)
    $C wc.test two 3 >"$log" 2>&1 || fail "client exit"
    [ "$(grep -c '^READY 0' "$log")" -eq 3 ] && [ "$(grep -c '^READY 1' "$log")" -eq 3 ] || fail "two sessions"
    echo "PASS two-sessions" ;;
resize)
    $C wc.test stream >"$log" 2>&1 & cpid=$!
    sleep 1; kill -USR1 "$TEST_APP_PID"; sleep 1.5
    kill $cpid 2>/dev/null
    sizes=$(grep '^READY' "$log" | awk '{print $3}' | sort -u | wc -l)
    [ "$sizes" -ge 2 ] || fail "size did not change"
    last=$(grep '^READY' "$log" | tail -1)
    echo "PASS resize-while-capturing ($(grep '^READY' "$log" | awk '{print $3}' | sort -u | tr '\n' ' '))" ;;
close)
    $C wc.test stream >"$log" 2>&1 & cpid=$!
    sleep 1; kill -TERM "$TEST_APP_PID"; sleep 1
    grep -q '^STOPPED 0' "$log" || fail "no stopped event"
    wait $cpid || fail "client did not exit cleanly"
    alive || fail "compositor IPC dead"
    echo "PASS close-while-capturing" ;;
minimize)
    $C wc.test stream >"$log" 2>&1 & cpid=$!
    sleep 1; kill -USR2 "$TEST_APP_PID"; sleep 1
    alive || fail "compositor IPC dead after minimize"
    kill -TERM "$TEST_APP_PID"; sleep 1
    grep -q '^STOPPED 0' "$log" || fail "no stopped after close of minimized window"
    alive || fail "compositor IPC dead"
    echo "PASS minimize-while-capturing ($(grep -c '^READY' "$log") frames)" ;;
offscreen)
    # Window left behind on workspace (0,0) while the output shows (1,0).
    python3 -I "$(dirname "$0")/wf-ipc.py" vswitch/set-workspace '{"x": 1, "y": 0, "output-id": 1}' >/dev/null
    sleep 0.5
    $C wc.test stream >"$log" 2>&1 & cpid=$!
    sleep 2; kill $cpid 2>/dev/null
    frames=$(grep -c '^READY' "$log"); distinct=$(grep '^READY' "$log" | awk '{print $5}' | sort -u | wc -l)
    [ "$frames" -ge 8 ] && [ "$distinct" -ge 2 ] || fail "offscreen frames=$frames distinct=$distinct"
    echo "PASS offscreen ($frames frames, $distinct distinct)" ;;
move-output)
    # Needs HEADLESS_OUTPUTS=2: the shared window moves to the second monitor.
    $C wc.test stream >"$log" 2>&1 & cpid=$!
    sleep 1
    vid=$(python3 -I "$(dirname "$0")/wf-ipc.py" window-rules/list-views | python3 -c 'import json,sys; print(next(v["id"] for v in json.load(sys.stdin) if v.get("app-id")=="wc.test"))')
    oid=$(python3 -I "$(dirname "$0")/wf-ipc.py" window-rules/list-outputs | python3 -c 'import json,sys; print(json.load(sys.stdin)[-1]["id"])')
    python3 -I "$(dirname "$0")/wf-ipc.py" window-rules/configure-view "{\"id\": $vid, \"output_id\": $oid}" | grep -q ok || fail "move failed"
    before=$(grep -c '^READY' "$log"); sleep 1.5; after=$(grep -c '^READY' "$log")
    kill $cpid 2>/dev/null
    [ "$after" -gt "$before" ] || fail "no frames after moving output ($before -> $after)"
    alive || fail "compositor IPC dead"
    echo "PASS move-output ($before -> $after frames)" ;;
*) echo "unknown scenario"; exit 2 ;;
esac
