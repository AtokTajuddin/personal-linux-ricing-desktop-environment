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
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "$*" >> "$DMS_LOG"\n' > "$TMP/bin/dms"
chmod +x "$TMP/bin/wlr-randr" "$TMP/bin/notify-send" "$TMP/bin/dms"
: > "$TMP/dms.log"
cp "$ROOT/home/.config/wayfire/wayfire.ini" "$TMP/wayfire.ini"

edp='{"name":"eDP-2","enabled":ENABLED,"scale":1.375,"modes":[{"width":2560,"height":1600,"current":true,"preferred":true}]}'
hdmi='{"name":"HDMI-A-1","enabled":ENABLED,"scale":1.0,"modes":[{"width":1920,"height":1080,"current":true,"preferred":true}]}'
outputs() { # outputs <edp-enabled> [hdmi-enabled]
    o="[$(echo "$edp" | sed "s/ENABLED/$1/")"
    [ -n "${2:-}" ] && o="$o,$(echo "$hdmi" | sed "s/ENABLED/$2/")"
    echo "$o]" > "$TMP/outputs.json"
}
dm() {
    env PATH="$TMP/bin:$PATH" FAKE_OUTPUTS="$TMP/outputs.json" XDG_CURRENT_DESKTOP=wayfire:wlroots DMS_LOG="$TMP/dms.log" \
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

# --- display-mode current: one JSON line for the Super+P panel
is() { # is <label> <actual> <expected substring>
    case "$2" in *"$3"*) echo "ok   $1" ;; *) echo "FAIL $1: got '$2'"; fail=1 ;; esac
}
outputs true;            is "current without a monitor: no external" "$(dm current)" '"external": null'
                         is "current without a monitor: laptop only" "$(dm current)" '"mode": "internal"'
outputs true true;       dm extend;   is "current after extend" "$(dm current)" '"mode": "extend"'
                         is "current names the monitor" "$(dm current)" '"external": "HDMI-A-1"'
                         dm mirror;   is "current after mirror" "$(dm current)" '"mode": "mirror"'
outputs false true;      is "current with the panel off" "$(dm current)" '"mode": "external"'
outputs true false;      is "current with the monitor off" "$(dm current)" '"mode": "internal"'

# --- plugging in a monitor opens the panel (once), unplugging does not
outputs true;            dm auto; : > "$TMP/dms.log"
outputs true false;      dm auto;  is "plug-in opens the panel" "$(cat "$TMP/dms.log")" "displayMode open hotplug"
                         dm auto;  is "same monitor again: no second panel" "$(wc -l < "$TMP/dms.log" | tr -d ' ')" "1"
outputs true;            dm auto;  is "unplug: no panel" "$(wc -l < "$TMP/dms.log" | tr -d ' ')" "1"

# --- DMS not running (login): plugging in still applies the mode and exits cleanly
printf '#!/bin/sh\necho "no DMS instance" >&2; exit 1\n' > "$TMP/bin/dms"
outputs true;            dm auto
outputs true false;      if dm auto; then echo "ok   plug-in without DMS exits 0"; else echo "FAIL plug-in without DMS exits non-zero"; fail=1; fi
                         check "plug-in without DMS still applies the mode" HDMI-A-1 "mode = "

# --- Duplicate on a screen with another shape: the laptop switches to a matching resolution
modes() { # modes <w>x<h>[*] ... ; * marks preferred+current
    m=""; for x in "$@"; do
        p=false; case "$x" in *'*') p=true; x="${x%\*}" ;; esac
        m="$m${m:+,}{\"width\":${x%x*},\"height\":${x#*x},\"refresh\":165.003998,\"current\":$p,\"preferred\":$p}"
    done; echo "[$m]"
}
panel="{\"name\":\"eDP-2\",\"enabled\":true,\"scale\":1.375,\"modes\":$(modes '2560x1600*' 1920x1200 1920x1080 1280x800 1024x768)}"
ext() { echo "[$panel,{\"name\":\"HDMI-A-1\",\"enabled\":true,\"scale\":1.0,\"modes\":$(modes "$@")}]" > "$TMP/outputs.json"; }
ext '1920x1080*' 1280x720;  dm mirror;  check "duplicate to a 16:9 TV: laptop at 1920x1080" eDP-2 "mode = 1920x1080@165004"
                            check "duplicate to a 16:9 TV: TV mirrors" HDMI-A-1 "mode = mirror eDP-2"
                            dm extend;  check "leaving duplicate restores the laptop mode" eDP-2 "mode = auto"
ext '1024x768*' 800x600;    dm mirror;  check "duplicate to a 4:3 projector: laptop at 1024x768" eDP-2 "mode = 1024x768@165004"
ext '1280x800*';            dm mirror;  check "duplicate to a 16:10 projector: laptop untouched" eDP-2 "mode = auto"
ext '2560x1080*';           dm mirror;  check "duplicate to 21:9 with no matching mode: laptop untouched" eDP-2 "mode = auto"
ext '3840x2160*' 1920x1080; dm mirror;  check "duplicate to a 4K TV: largest 16:9 laptop mode" eDP-2 "mode = 1920x1080@165004"
# while duplicating, the laptop really runs 1920x1080; extend must place the monitor by the native width
panel="{\"name\":\"eDP-2\",\"enabled\":true,\"scale\":1.375,\"modes\":[{\"width\":2560,\"height\":1600,\"refresh\":165.003998,\"current\":false,\"preferred\":true},{\"width\":1920,\"height\":1080,\"refresh\":165.003998,\"current\":true,\"preferred\":false}]}"
ext '1920x1080*';           dm extend;  check "extend after duplicate uses the native laptop width" HDMI-A-1 "position = 1862,0"
# end of a presentation: unplug while duplicating -> the laptop goes back to its native mode
ext '1920x1080*';           dm mirror; dm auto
echo "[$panel]" > "$TMP/outputs.json"
                            dm auto;    check "unplug during duplicate restores the laptop mode" eDP-2 "mode = auto"

# --- display-cast (Super+K): starts gnome-network-displays without blocking the keybinding
# shellcheck disable=SC2016
printf '#!/bin/sh\necho started >> "$GND_LOG"\nsleep 5\n' > "$TMP/bin/gnome-network-displays"
chmod +x "$TMP/bin/gnome-network-displays"
cast() { env PATH="$TMP/bin:$PATH" GND_LOG="$TMP/gnd.log" sh "$ROOT/home/.local/bin/display-cast"; }
t0=$(date +%s%N); cast; cast; t1=$(date +%s%N)
is "display-cast returns at once" "$(( (t1 - t0) / 1000000 < 1000 ))" "1"
sleep 0.5
is "display-cast starts gnome-network-displays each time (GTK raises the open window)" "$(wc -l < "$TMP/gnd.log" 2>/dev/null | tr -d ' ')" "2"

exit "$fail"
