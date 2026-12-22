#!/usr/bin/env bash
# desktop-ricing installer: labwc + DMS and Wayfire + DMS (Dux Modular Shell) desktops
# for Arch and Fedora.
#
#   ./install.sh                 full install (packages, user config, session entry, DMS tweaks)
#   ./install.sh --no-packages   only deploy configs
#   ./install.sh --no-system     skip everything that needs sudo (packages, session file, groups)
#   ./install.sh --dry-run       print what would happen, change nothing
#
# Existing files are backed up to ~/.local/state/desktop-ricing/backups/<timestamp>/.
set -euo pipefail
USER="${USER:-$(id -un)}"

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$HOME/.local/state/desktop-ricing/backups/$STAMP"
DO_PACKAGES=1
DO_SYSTEM=1
DRY=0

for arg in "$@"; do
    case "$arg" in
        --no-packages) DO_PACKAGES=0 ;;
        --no-system) DO_SYSTEM=0; DO_PACKAGES=0 ;;
        --dry-run) DRY=1 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 1 ;;
    esac
done

c_info=$'\e[1;34m'; c_ok=$'\e[1;32m'; c_warn=$'\e[1;33m'; c_off=$'\e[0m'
info() { printf '%s==>%s %s\n' "$c_info" "$c_off" "$*"; }
ok()   { printf '%s ok%s %s\n' "$c_ok" "$c_off" "$*"; }
warn() { printf '%s !!%s %s\n' "$c_warn" "$c_off" "$*"; }
run()  { if [ "$DRY" = 1 ]; then echo "   [dry-run] $*"; else "$@"; fi; }

[ "$(id -u)" = 0 ] && { echo "Run as your normal user, not root (sudo is used where needed)." >&2; exit 1; }

# ---------------------------------------------------------------- distro
# shellcheck source=/dev/null
. /etc/os-release
DISTRO=""
case " ${ID:-} ${ID_LIKE:-} " in
    *" arch "*) DISTRO=arch ;;
    *" fedora "*) DISTRO=fedora ;;
esac
[ -n "$DISTRO" ] || { echo "Unsupported distro: ${PRETTY_NAME:-unknown} (Arch- or Fedora-based only)." >&2; exit 1; }
info "Detected ${PRETTY_NAME:-$ID} -> $DISTRO"

ARCH_PKGS=(
    labwc wayfire dux-shell quickshell matugen xorg-xwayland
    xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk
    wtype wlr-randr swayidle wl-clipboard cliphist inotify-tools libinput-tools
    grim slurp ghostty fish python libxml2 gnome-keyring polkit meson gcc pkgconf
    inter-font breeze-cursors mesa libnotify sound-theme-freedesktop flameshot zenity
    gnome-network-displays vulkan-headers
)
FEDORA_PKGS=(
    labwc wayfire dms quickshell matugen xorg-x11-server-Xwayland
    xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk
    wtype wlr-randr swayidle wl-clipboard cliphist inotify-tools libinput-utils
    grim slurp ghostty fish python3 libxml2 gnome-keyring polkit git make
    meson gcc-c++ pkgconf wayfire-devel flameshot zenity gnome-network-displays
    vulkan-headers cairo-devel pango-devel
    rsms-inter-fonts breeze-cursor-theme mesa-dri-drivers mesa-libEGL mesa-libGL
    libnotify sound-theme-freedesktop
)

install_arch() {
    info "Installing packages with pacman"
    run sudo pacman -S --needed --noconfirm "${ARCH_PKGS[@]}"
    if ! command -v libinput-gestures >/dev/null; then
        if pacman -Si libinput-gestures >/dev/null 2>&1; then
            run sudo pacman -S --needed --noconfirm libinput-gestures
        elif command -v paru >/dev/null; then
            run paru -S --needed --noconfirm libinput-gestures
        elif command -v yay >/dev/null; then
            run yay -S --needed --noconfirm libinput-gestures
        else
            install_gestures_from_source
        fi
    fi
    # Bibata cursor: CachyOS/Chaotic-AUR repos or the AUR (falls back to breeze_cursors)
    if ! cursor_theme_installed Bibata-Modern-Classic; then
        if pacman -Si bibata-cursor-theme >/dev/null 2>&1; then
            run sudo pacman -S --needed --noconfirm bibata-cursor-theme || true
        elif command -v paru >/dev/null; then
            run paru -S --needed --noconfirm bibata-cursor-theme-bin || true
        elif command -v yay >/dev/null; then
            run yay -S --needed --noconfirm bibata-cursor-theme-bin || true
        fi
    fi
}

cursor_theme_installed() {
    local d
    for d in "$HOME/.local/share/icons" "$HOME/.icons" /usr/share/icons; do
        [ -d "$d/$1/cursors" ] && return 0
    done
    return 1
}

install_fedora() {
    info "Enabling COPR repos (duxlabs/dms, scottames/ghostty)"
    run sudo dnf install -y dnf-plugins-core
    run sudo dnf copr enable -y duxlabs/dms
    run sudo dnf copr enable -y scottames/ghostty
    info "Installing packages with dnf"
    local skip=(--setopt=strict=0)
    dnf --version 2>/dev/null | grep -qi dnf5 && skip=(--skip-unavailable)
    run sudo dnf install -y "${skip[@]}" "${FEDORA_PKGS[@]}"
    command -v libinput-gestures >/dev/null || install_gestures_from_source
}

install_gestures_from_source() {
    info "Installing libinput-gestures from source (github.com/bulletmark/libinput-gestures)"
    local tmp; tmp="$(mktemp -d)"
    run git clone --depth 1 https://github.com/bulletmark/libinput-gestures.git "$tmp/libinput-gestures"
    run sudo make -C "$tmp/libinput-gestures" install
}

if [ "$DO_PACKAGES" = 1 ]; then
    "install_$DISTRO"
else
    info "Skipping packages"
fi

# ---------------------------------------------------------------- user files
backup() {
    local target="$1"
    if [ -e "$target" ] && [ "$DRY" = 0 ]; then
        mkdir -p "$BACKUP/$(dirname "${target#"$HOME"/}")"
        cp -a "$target" "$BACKUP/${target#"$HOME"/}"
    fi
}

deploy() { # deploy <repo-relative src> <absolute dest>
    local src="$REPO/$1" dest="$2"
    backup "$dest"
    if [ "$DRY" = 1 ]; then echo "   [dry-run] install $1 -> $dest"; return; fi
    mkdir -p "$(dirname "$dest")"
    if grep -Iq . "$src" 2>/dev/null && grep -q '@HOME@' "$src"; then
        sed "s#@HOME@#$HOME#g" "$src" > "$dest"
        chmod --reference="$src" "$dest"
    else
        cp -a "$src" "$dest"
    fi
}

info "Deploying user config (backups in $BACKUP)"
while IFS= read -r -d '' f; do
    rel="${f#"$REPO"/home/}"
    deploy "home/$rel" "$HOME/$rel"
done < <(find "$REPO/home" -type f -print0)
deploy scripts/ricing-apply-dms "$HOME/.local/bin/ricing-apply-dms"
deploy dms/overrides.json "$HOME/.local/share/desktop-ricing/dms-overrides.json"
run mkdir -p "$HOME/Pictures/Screenshots"
ok "user config deployed"

# ---------------------------------------------------------------- wayfire plugins
# build_wf_plugin <dir under wayfire-plugins/> <what it is for> <what breaks without it>
# Builds into ~/.local/lib/wayfire, where wayfire.ini loads it by absolute path.
build_wf_plugin() {
    local name="$1" what="$2" without="$3" bdir
    if ! command -v meson >/dev/null || ! pkg-config --exists wayfire 2>/dev/null; then
        warn "meson or Wayfire headers missing: skipped $name ($without)"
        return 1
    fi
    info "Building the $name Wayfire plugin ($what)"
    if [ "$DRY" = 1 ]; then
        echo "   [dry-run] meson setup + ninja install wayfire-plugins/$name -> ~/.local/lib/wayfire"
        return 0
    fi
    bdir="$(mktemp -d)"
    if meson setup "$bdir" "$REPO/wayfire-plugins/$name" --prefix="$HOME/.local" --libdir=lib >/dev/null \
        && ninja -C "$bdir" install >/dev/null; then
        ok "$name installed to ~/.local/lib/wayfire"
        rm -rf "$bdir"
        return 0
    fi
    rm -rf "$bdir"
    warn "$name build failed: $without"
    return 1
}

build_wf_plugin kde-scale "Plasma-style open/close/minimize animation" \
    "windows open without animation; set [animate] to zoom in wayfire.ini" || true
# decor-wide: stock Wayfire titlebars with 24px corner resize zones. Needs vulkan-headers.
if ! build_wf_plugin decor-wide "titlebars with wide resize corners" \
    "falling back to Wayfire's stock 'decoration' plugin" && [ "$DRY" = 0 ] \
    && [ ! -f "$HOME/.local/lib/wayfire/libdecorwide.so" ]; then
    sed -i "s#$HOME/.local/lib/wayfire/libdecorwide.so#decoration#" "$HOME/.config/wayfire/wayfire.ini"
fi
# window-capture: lets screen sharing (Zoom, browsers, OBS) offer single windows.
build_wf_plugin window-capture "per-window screen sharing" \
    "screen sharing will offer whole screens only" || true
# xwayland-popup-focus: X11 menus opened from toolbars Wayfire cannot focus
# (Zoom's screen-share "More" menu) would otherwise close the instant they open.
build_wf_plugin xwayland-popup-focus "Zoom share-toolbar menus" \
    "Zoom's share-toolbar menus may close instantly" || true

# ---------------------------------------------------------------- system bits
if [ "$DO_SYSTEM" = 1 ]; then
    info "Installing the 'labwc + DMS' and 'Wayfire + DMS' login sessions"
    for sess in labwc-hybrid wayfire-dms; do
        tmpdesk="$(mktemp)"
        sed "s#@HOME@#$HOME#g" "$REPO/system/$sess.desktop.in" > "$tmpdesk"
        run sudo install -Dm644 "$tmpdesk" "/usr/share/wayland-sessions/$sess.desktop"
        rm -f "$tmpdesk"
    done
    if ! id -nG "$USER" | tr ' ' '\n' | grep -qx input; then
        info "Adding $USER to the 'input' group (touchpad gestures; needs re-login)"
        run sudo usermod -aG input "$USER"
    fi
else
    warn "Skipped session entry and input group (--no-system)"
fi

# ---------------------------------------------------------------- desktop tweaks
info "Applying desktop tweaks"
CURSOR_THEME=Bibata-Modern-Classic
CURSOR_SIZE=36
if ! cursor_theme_installed "$CURSOR_THEME"; then
    warn "$CURSOR_THEME cursor not installed, using breeze_cursors"
    CURSOR_THEME=breeze_cursors
    run sed -i "s/^XCURSOR_THEME=.*/XCURSOR_THEME=$CURSOR_THEME/" "$HOME/.config/labwc/environment"
fi
if command -v gsettings >/dev/null; then
    run gsettings set org.gnome.desktop.interface cursor-theme "$CURSOR_THEME" || true
    run gsettings set org.gnome.desktop.interface cursor-size "$CURSOR_SIZE" || true
fi
for ini in "$HOME/.config/gtk-3.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"; do
    [ "$DRY" = 1 ] && { echo "   [dry-run] cursor $CURSOR_THEME $CURSOR_SIZE -> $ini"; continue; }
    backup "$ini"
    mkdir -p "$(dirname "$ini")"
    [ -f "$ini" ] || printf '[Settings]\n' > "$ini"
    for kv in "gtk-cursor-theme-name=$CURSOR_THEME" "gtk-cursor-theme-size=$CURSOR_SIZE"; do
        if grep -q "^${kv%%=*}=" "$ini"; then sed -i "s/^${kv%%=*}=.*/$kv/" "$ini"; else sed -i "/^\[Settings\]/a $kv" "$ini"; fi
    done
done
run mkdir -p "$HOME/.icons/default"
[ "$DRY" = 1 ] || printf '[Icon Theme]\nInherits=%s\n' "$CURSOR_THEME" > "$HOME/.icons/default/index.theme"
if [ -f "$HOME/.config/kdeglobals" ] && command -v kwriteconfig6 >/dev/null; then
    backup "$HOME/.config/kdeglobals"
    run kwriteconfig6 --file kdeglobals --group General --key TerminalApplication ghostty
    run kwriteconfig6 --file kdeglobals --group General --key TerminalService com.mitchellh.ghostty.desktop
fi

# ---------------------------------------------------------------- DMS overrides
if [ -f "$HOME/.config/dms/settings.json" ]; then
    info "Applying DMS overrides now"
    run "$HOME/.local/bin/ricing-apply-dms"
else
    info "DMS has not run yet: overrides will be applied automatically on first login"
    run mkdir -p "$HOME/.local/state/desktop-ricing"
    run touch "$HOME/.local/state/desktop-ricing/dms-pending"
fi

# ---------------------------------------------------------------- verify
info "Checking required commands"
missing=()
for cmd in labwc wayfire dms quickshell ghostty fish wtype wlr-randr swayidle wl-paste cliphist inotifywait libinput-gestures grim slurp python3 flameshot zenity; do
    command -v "$cmd" >/dev/null || missing+=("$cmd")
done
if [ "${#missing[@]}" -eq 0 ]; then
    ok "all required commands found"
else
    warn "missing: ${missing[*]} (install them manually, then re-run with --no-packages)"
fi

mode_line="$(sh "$REPO/home/.local/bin/labwc-session" --check 2>/dev/null | head -1)"
[ -n "$mode_line" ] && info "Rendering at login: $mode_line (software = no 3D GPU, CPU rendering)"

echo
ok "Done. Log out, pick 'labwc + DMS' or 'Wayfire + DMS' (window animations) on the login screen, and log in."
echo "   Set your monitor scale/mode in ~/.config/labwc/outputs.sh and [output:*] in ~/.config/wayfire/wayfire.ini."
