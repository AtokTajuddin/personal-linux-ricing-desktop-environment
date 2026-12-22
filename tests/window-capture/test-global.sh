#!/bin/sh
# Task 1: the protocol global exists and the test window is mapped.
set -u
globals=$(WAYLAND_DEBUG=1 wlr-randr 2>&1 >/dev/null | grep -o 'global([0-9]*, "[a-z_0-9]*"' )
echo "$globals" | grep -q ext_foreign_toplevel_image_capture_source_manager_v1 \
    && echo "PASS global" || { echo "FAIL global missing"; exit 1; }
out=$(python3 -I "$(dirname "$0")/wf-ipc.py" window-rules/list-views)

echo "$out" | grep -q "\"app-id\": \"wc.test\"" && echo "PASS test-window" || { echo "FAIL test-window"; exit 1; }
