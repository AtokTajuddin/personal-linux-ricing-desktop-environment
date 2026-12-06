#!/bin/sh
# Checks for the Wayfire session config (run in CI and locally).
set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
INI="$REPO/home/.config/wayfire/wayfire.ini"
fail=0

# '#' starts a comment in wayfire.ini: a value written as "= #rrggbb" is silently empty.
if grep -nE '^[^#;].*=[[:space:]]*#' "$INI"; then
    echo "FAIL unescaped '#' in option values above (write \\#rrggbbaa)"; fail=1
else
    echo "ok   no unescaped colors"
fi

# The DMS palette script must keep the file stable and write escaped colors.
tmp="$(mktemp -d)"
mkdir -p "$tmp/.config/wayfire" "$tmp/.cache/dms"
cp "$INI" "$tmp/.config/wayfire/wayfire.ini"
cat > "$tmp/.cache/dms/dms-colors.json" <<'JSON'
{"mode": "dark", "colors": {"dark": {"surface_container_high": "#112233", "surface_container": "#445566", "on_surface": "#778899"}}}
JSON
HOME="$tmp" python3 "$REPO/home/.local/bin/wayfire-dms-theme" >/dev/null
if grep -qx 'active_color = \\#112233ff' "$tmp/.config/wayfire/wayfire.ini" &&
   grep -qx 'font_color = \\#778899ff' "$tmp/.config/wayfire/wayfire.ini"; then
    echo "ok   wayfire-dms-theme writes escaped palette colors"
else
    echo "FAIL wayfire-dms-theme output"; fail=1
fi
before="$(cksum < "$tmp/.config/wayfire/wayfire.ini")"
HOME="$tmp" python3 "$REPO/home/.local/bin/wayfire-dms-theme" >/dev/null
if [ "$before" = "$(cksum < "$tmp/.config/wayfire/wayfire.ini")" ]; then
    echo "ok   second run changes nothing"
else
    echo "FAIL not idempotent"; fail=1
fi
rm -rf "$tmp"

# Portal configs for both sessions must stay identical.
if cmp -s "$REPO/home/.config/xdg-desktop-portal/labwc-portals.conf" "$REPO/home/.config/xdg-desktop-portal/wayfire-portals.conf"; then
    echo "ok   portal configs match"
else
    echo "FAIL labwc-portals.conf and wayfire-portals.conf differ"; fail=1
fi
exit "$fail"
