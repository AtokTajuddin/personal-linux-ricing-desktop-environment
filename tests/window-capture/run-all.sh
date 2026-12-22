#!/bin/sh
# Run every window-capture scenario, each in a fresh headless Wayfire.
so=${1:-$HOME/.cache/wc-build/libwindow-capture.so}
export CAPTURE_CLIENT=${CAPTURE_CLIENT:-$HOME/.cache/wc-client/capture-client}
if [ ! -x "$CAPTURE_CLIENT" ]; then  # build the protocol test client once
    B=$(dirname "$CAPTURE_CLIENT"); P=/usr/share/wayland-protocols/staging; mkdir -p "$B"
    for x in ext-foreign-toplevel-list/ext-foreign-toplevel-list-v1 ext-image-capture-source/ext-image-capture-source-v1 \
             ext-image-copy-capture/ext-image-copy-capture-v1; do
        n=$(basename $x)
        wayland-scanner client-header $P/$x.xml "$B/$n-client-protocol.h"
        wayland-scanner private-code $P/$x.xml "$B/$n-protocol.c"
    done
    gcc -O1 -Wall -I"$B" -o "$CAPTURE_CLIENT" capture-client.c "$B"/*-protocol.c -lwayland-client || exit 1
fi
cd "$(dirname "$0")"
rc=0
./run-headless.sh "$so" ./test-global.sh || rc=1
for s in frames two resize close minimize offscreen; do
    ./run-headless.sh "$so" ./test-capture.sh "$s" || rc=1
done
HEADLESS_OUTPUTS=2 ./run-headless.sh "$so" ./test-capture.sh move-output || rc=1
./chooser-test.sh || rc=1
./run-headless.sh "$so" ./chooser-ui-test.sh || rc=1
[ $rc -eq 0 ] && echo "ALL PASS" || echo "SOME FAILED"
exit $rc
