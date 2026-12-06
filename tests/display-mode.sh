#!/bin/sh
# Checks display-mode (Super+P / hotplug) against a fake wlr-randr and a copy of wayfire.ini.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
mkdir -p "$TMP/bin"
# shellcheck disable=SC2016  # expanded by the stub, not here
printf '#!/bin/sh\ncat "$FAKE_OUTPUTS"\n' > "$TMP/bin/wlr-randr"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/notify-send"
chmod +x "$TMP/bin/wlr-randr" "$TMP/bin/notify-send"
cp "$ROOT/home/.config/wayfire/wayfire.ini" "$TMP/wayfire.ini"

edp='{"name":"eDP-2","enabled":ENABLED,"scale":1.375,"modes":[{"width":2560,"height":1600,"current":true,"preferred":true}]}'
hdmi='{"name":"HDMI-A-1","enabled":ENABLED,"scale":1.0,"modes":[{"width":1920,"height":1080,"current":true,"preferred":true}]}'
outputs() { # outputs <edp-enabled> [hdmi-enabled]
    o="[$(echo "$edp" | sed "s/ENABLED/$1/")"
    [ -n "${2:-}" ] && o="$o,$(echo "$hdmi" | sed "s/ENABLED/$2/")"
    echo "$o]" > "$TMP/outputs.json"
}
dm() {
    env PATH="$TMP/bin:$PATH" FAKE_OUTPUTS="$TMP/outputs.json" XDG_CURRENT_DESKTOP=wayfire:wlroots \
        DISPLAY_MODE_INI="$TMP/wayfire.ini" DISPLAY_MODE_STATE="$TMP/state" \
        python3 "$ROOT/home/.local/bin/display-mode" "$@"
}
section() { awk -v s="[output:$1]" '$0==s{f=1;next} /^\[/{f=0} f&&NF' "$TMP/wayfire.ini" | tr '\n' ' '; }
check() { # check <label> <output> <expected substring>
    if section "$2" | grep -q "$3"; then echo "ok   $1"; else echo "FAIL $1: [output:$2] = $(section "$2")"; fail=1; fi
}

outputs true;            dm auto;  check "login without monitor leaves the panel alone" eDP-2 "scale = 1.375"
outputs true false;      dm auto;  check "plugging in a monitor extends to the right" HDMI-A-1 "position = 1862,0"
                                   check "extend keeps the panel scale" eDP-2 "scale = 1.375"
outputs true true;       dm;       check "Super+P after extend mirrors" HDMI-A-1 "mode = mirror eDP-2"
                         dm;       check "Super+P again: external only" eDP-2 "mode = off"
outputs false;           dm auto;  check "unplugging with the panel off turns the panel back on" eDP-2 "mode = auto"
outputs true false;      dm auto;  check "re-plugging restores the last mode (external only)" eDP-2 "mode = off"
outputs false true;      dm internal; outputs true false
                         dm auto;  check "a spurious udev event keeps laptop only" HDMI-A-1 "mode = off"

exit "$fail"
