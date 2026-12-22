#!/bin/sh
# Headless check for the xwayland-popup-focus plugin.
# 1. Without the plugin the fake Zoom menu must close by itself (bug reproduced).
# 2. With the plugin it must stay open and still close on an outside click.
set -eu
here=$(dirname "$(realpath "$0")")
so=${1:-$HOME/.local/lib/wayfire/libxwayland-popup-focus.so}
bin="${XDG_CACHE_HOME:-$HOME/.cache}/xpf/fake-zoom"
mkdir -p "$(dirname "$bin")"
cc -O2 -Wall -o "$bin" "$here/fake-zoom.c" -lX11
export FAKE_ZOOM="$bin" XWAYLAND=true PLUGINS_OVERRIDE="ipc ipc-rules stipc"
echo "== without plugin"
EXPECT=closed "$here/../window-capture/run-headless.sh" none "$here/test-menu.sh"
echo "== with plugin"
EXPECT=open "$here/../window-capture/run-headless.sh" "$so" "$here/test-menu.sh"
echo "ALL PASS"
