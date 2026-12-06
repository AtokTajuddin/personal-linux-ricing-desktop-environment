#!/bin/sh
# Checks labwc-session's rendering-mode detection against fake /sys/class/drm trees.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SESSION="$ROOT/home/.local/bin/labwc-session"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0

# fixture <name> <has-render-node 0|1> <card:driver:boot_vga[:connected|disconnected]>...
fixture() {
    name=$1 render=$2
    shift 2
    mkdir -p "$TMP/$name/sys" "$TMP/$name/dri" "$TMP/$name/drivers"
    for spec in "$@"; do
        IFS=: read -r card driver bootvga connected <<SPEC
$spec
SPEC
        mkdir -p "$TMP/$name/sys/$card/device" "$TMP/$name/drivers/$driver"
        ln -s "$TMP/$name/drivers/$driver" "$TMP/$name/sys/$card/device/driver"
        echo "$bootvga" > "$TMP/$name/sys/$card/device/boot_vga"
        touch "$TMP/$name/dri/$card"
        if [ -n "$connected" ]; then  # connected | disconnected (port present, no monitor)
            mkdir -p "$TMP/$name/sys/$card-HDMI-A-1"
            echo "$connected" > "$TMP/$name/sys/$card-HDMI-A-1/status"
        fi
    done
    [ "$render" = 1 ] && touch "$TMP/$name/dri/renderD128"
    return 0
}

expect() { # expect <name> <mode> [WLR_DRM_DEVICES]   (extra env via EXTRA="VAR=x")
    # shellcheck disable=SC2086
    out="$(env -i PATH="$PATH" ${EXTRA:-} DRM_SYSFS="$TMP/$1/sys" DRI_DIR="$TMP/$1/dri" sh "$SESSION" --check)"
    mode="$(echo "$out" | sed -n 's/^mode=\([a-z]*\).*/\1/p')"
    devices="$(echo "$out" | sed -n 's/^WLR_DRM_DEVICES=//p')"
    want_devices="${3:-}"
    [ -n "$want_devices" ] && want_devices="$TMP/$1/dri/$want_devices"
    if [ "$mode" = "$2" ] && [ "$devices" = "$want_devices" ]; then
        echo "ok   $1: $mode ${devices:+($devices)}"
    else
        echo "FAIL $1: got mode=$mode devices=$devices, want mode=$2 devices=$want_devices"
        fail=1
    fi
}

fixture simpledrm   0 card0:simpledrm:0
fixture qemu-bochs  0 card0:bochs-drm:1
fixture virtualbox  0 card0:vboxvideo:1
fixture virtio-3d   1 card0:virtio_gpu:1
fixture single-gpu  1 card0:amdgpu:1
fixture hybrid      1 card0:nvidia:0 card1:amdgpu:1
fixture hybrid-hdmi 1 card0:nvidia:0:connected card1:i915:1
fixture hybrid-port 1 card0:nvidia:0:disconnected card1:amdgpu:1

expect simpledrm   software
expect qemu-bochs  software
expect virtualbox  software
expect virtio-3d   gpu
expect single-gpu  gpu
expect hybrid      hybrid "card1"
expect hybrid-hdmi hybrid "card1:$TMP/hybrid-hdmi/dri/card0"
expect hybrid-port hybrid "card1:$TMP/hybrid-port/dri/card0"
EXTRA=LABWC_DGPU_DISPLAYS=login expect hybrid-port hybrid "card1"

forced="$(env -i PATH="$PATH" DRM_SYSFS="$TMP/single-gpu/sys" DRI_DIR="$TMP/single-gpu/dri" LABWC_RENDER_MODE=software sh "$SESSION" --check)"
if echo "$forced" | grep -q '^WLR_RENDERER=pixman$'; then echo "ok   forced software sets pixman"; else echo "FAIL forced software"; fail=1; fi

exit "$fail"
