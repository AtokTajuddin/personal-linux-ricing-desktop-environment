<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
    <img alt="labwc + DMS" src="assets/logo-light.svg" width="720">
  </picture>
</p>

<p align="center">
  <a href="https://archlinux.org"><img alt="Arch Linux: supported" src="https://img.shields.io/badge/Arch_Linux-supported-1793D1?logo=archlinux&logoColor=white"></a>
  <a href="https://fedoraproject.org"><img alt="Fedora: supported" src="https://img.shields.io/badge/Fedora-supported-51A2DA?logo=fedora&logoColor=white"></a>
  <a href="https://wayland.freedesktop.org"><img alt="Wayland" src="https://img.shields.io/badge/Wayland-native-FFBC00?logo=wayland&logoColor=white"></a>
  <a href="https://github.com/labwc/labwc"><img alt="labwc 0.20" src="https://img.shields.io/badge/labwc-0.20-6750a4"></a>
  <a href="https://github.com/WayfireWM/wayfire"><img alt="Wayfire 0.11" src="https://img.shields.io/badge/Wayfire-0.11-6750a4"></a>
  <a href="https://github.com/duxlabs-dev/dux-shell"><img alt="DMS 2.1" src="https://img.shields.io/badge/DMS-2.1-6750a4"></a>
  <a href="#rendering-modes"><img alt="GPU: hybrid, single or none" src="https://img.shields.io/badge/GPU-hybrid_%7C_single_%7C_none-4f378b"></a>
</p>

<p align="center">
  <a href="https://github.com/AtokTajuddin/labwc-linux-ricing-desktop-environment/actions/workflows/check.yml"><img alt="checks" src="https://img.shields.io/github/actions/workflow/status/AtokTajuddin/labwc-linux-ricing-desktop-environment/check.yml?branch=main&label=checks&logo=githubactions&logoColor=white"></a>
  <a href="https://github.com/AtokTajuddin/labwc-linux-ricing-desktop-environment/commits/main"><img alt="last commit" src="https://img.shields.io/github/last-commit/AtokTajuddin/labwc-linux-ricing-desktop-environment/main"></a>
  <a href="https://github.com/AtokTajuddin/labwc-linux-ricing-desktop-environment"><img alt="repo size" src="https://img.shields.io/github/repo-size/AtokTajuddin/labwc-linux-ricing-desktop-environment"></a>
  <a href="https://github.com/AtokTajuddin/labwc-linux-ricing-desktop-environment/stargazers"><img alt="stars" src="https://img.shields.io/github/stars/AtokTajuddin/labwc-linux-ricing-desktop-environment?style=flat&logo=github"></a>
</p>

A light, mouse-first Wayland desktop that behaves like KDE Plasma or GNOME.
[DMS (Dux Modular Shell)](https://github.com/duxlabs-dev/dux-shell) is the bar, dock,
launcher, notification center and lock screen. There are two login sessions with the same
shell, keybinds and theme:

- **labwc + DMS** uses [labwc](https://github.com/labwc/labwc). It is the lightest option
  and has no window animations.
- **Wayfire + DMS** uses [Wayfire](https://github.com/WayfireWM/wayfire) and adds
  Plasma-like animations: windows grow in from 80% and fade in when they open, and
  shrink and fade out in place when they close or minimize, like Plasma's Scale effect.
  Maximize and snapping morph smoothly. Dragging windows and
  switching workspaces stay instant.

Built and used daily on a hybrid-GPU laptop (AMD 680M + RTX 3070) running CachyOS. The
installer supports Arch-based and Fedora-based systems.

![Desktop](screenshots/desktop.webp)

![Terminals snapped side by side](screenshots/terminals.webp)

| Launcher | Control center |
|---|---|
| ![Launcher](screenshots/launcher.webp) | ![Control center](screenshots/control-center.webp) |

## What you get

- **Auto-hiding top bar.** It stays hidden until the pointer touches the top edge,
  whatever the windows are doing. For Plasma's "Dodge Windows" instead (hide only while a
  maximized or fullscreen window is on the workspace), enable the bundled `smartBarHide`
  plugin: `dms ipc call plugins enable smartBarHide`.
- **macOS-style dock.** It auto-hides, has no background box, magnifies icons on hover,
  and shows dots under running apps. Pinned and running icons are merged into one, for
  every app. The `dockPinMatch` plugin maps window app-ids to the pinned `.desktop` ids
  automatically.
- **Pomodoro timer in the bar.** It sits next to the clock and uses the DMS theme
  colors. Left click opens the panel with the timer, phase switcher and settings
  (focus, short and long break length, rounds, auto-start, notification, sound). Right
  click starts or pauses. The timer keeps running across DMS restarts and is the same on
  every monitor.
- **Titlebars that follow the wallpaper theme.** `labwc-dms-theme` turns the DMS matugen
  palette into a labwc theme and regenerates it whenever the DMS colors change.
- **Runs with or without a GPU.** `labwc-session` picks the rendering setup at every
  login:
  - On hybrid laptops it renders on the GPU that drives the built-in panel, so the
    NVIDIA dGPU never draws the desktop. Its HDMI/DP ports are still usable: the dGPU
    is added for display output only, so a monitor can be plugged in at any time, and
    it stays runtime-suspended while nothing is connected to it.
  - Without a 3D-capable GPU (VMs without 3D acceleration, servers, `simpledrm`/`efifb`
    framebuffers, missing drivers) it switches to software rendering. labwc draws with
    pixman, and DMS and Ghostty use Mesa llvmpipe.
  - If labwc fails to start on the GPU, it retries in software mode automatically.
- **Touchpad.** Three-finger swipe switches workspace, with natural scroll and tap to
  click. On Wayfire the workspace follows your fingers.
- **Only the portal backends it needs.** By default `xdg-desktop-portal` on a wlroots
  desktop also starts the cosmic, gnome, hyprland and kde backends, about 250 MB, and
  the hyprland one crashes outside Hyprland. Both sessions limit it to wlr (screenshots,
  screen sharing), gtk, the kde file chooser and gnome-keyring. Plasma, GNOME and
  Hyprland sessions are not affected.
- **Quiet desktop.** Left/middle click and scroll on the wallpaper do nothing. Right
  click opens a small desktop menu.
- **Ghostty** is the default terminal. Its own config is not part of this repo, so it
  keeps whatever you already have in `~/.config/ghostty`.

## Install

```sh
git clone https://github.com/AtokTajuddin/labwc-linux-ricing-desktop-environment.git
cd labwc-linux-ricing-desktop-environment
./install.sh
```

Then log out, choose **labwc + DMS** or **Wayfire + DMS** on the login screen, and log in.

`install.sh` does the following:

- Detects Arch or Fedora (including derivatives such as CachyOS, EndeavourOS and Nobara).
- Installs the packages:
  - Arch uses `pacman`, plus `paru`/`yay` for `libinput-gestures`.
  - Fedora uses `dnf`, plus the `duxlabs/dms` and `scottames/ghostty` COPRs.
- Copies the config into `~`. Every file it replaces is backed up first to
  `~/.local/state/desktop-ricing/backups/<timestamp>/`.
- Adds both login sessions to `/usr/share/wayland-sessions/`.
- Adds you to the `input` group, which the touchpad gestures need.
- Merges the DMS tweaks (bar, dock, plugins, pinned apps) into your existing DMS
  settings, changing only the keys it sets. On a fresh install it waits for the first
  login, applies them, and restarts DMS once.

| Option | Effect |
|---|---|
| `--dry-run` | Show every step, change nothing |
| `--no-packages` | Only deploy the config |
| `--no-system` | Skip everything that needs `sudo` |

After installing, set your display scale and mode in `~/.config/labwc/outputs.sh` (run
`wlr-randr` to list outputs). For the Wayfire session, also set it in the
`[output:<name>]` section of `~/.config/wayfire/wayfire.ini`: Wayfire re-applies that
section whenever the file is saved, which would otherwise reset the scale to 100%.

### Keeping the repo up to date

`./sync.sh` copies the live config from your machine back into the repo, turning your
home path into `@HOME@`. Check the result with `git diff` and commit.

## Shortcuts

| Keys | Action |
|---|---|
| `Super` / `Alt+Space` / `Alt+F2` | App launcher |
| `Ctrl+Alt+T` / `Super+Enter` | Ghostty |
| `Super+E` | File manager |
| `Alt+Tab` / `Alt+Shift+Tab` | Switch windows, most recent first. On Wayfire an icon strip appears in the middle (DMS `altTab` plugin) and only the selected window comes forward when Alt is released; `Esc` cancels |
| `Super+Tab` | Cycle windows directly, without the strip (Wayfire) |
| `Super+S` / `Super+W` | Overview of all windows / of all workspaces (Wayfire) |
| `Super+Left` / `Super+Right` | Snap to the left or right half |
| `Super+Up` / `Super+Down` | Maximize / minimize |
| `Super+D` | Show desktop |
| `F11` | Fullscreen |
| `Alt+F4` / `Super+Q` | Close window |
| `Super+Ctrl+Left/Right`, `Ctrl+Alt+Left/Right` | Previous/next workspace |
| `Super+Ctrl+Shift+Left/Right` | Move window to the previous/next workspace |
| Three-finger swipe | Previous/next workspace |
| `Print` / `Super+Shift+S` | Screenshot of a selected region with the flameshot editor (`Ctrl+S` in its toolbox saves to a folder you pick) |
| `Super+Print` / `Shift+Print` | Screenshot of the whole screen |
| `Super+Shift+V` | Save the image on the clipboard to a file (dialog) |
| `Super+V` | Clipboard history |
| `Super+N` | Notifications |
| `Super+,` | DMS settings |
| `Super+L` | Lock |
| `Super+Escape` | Power menu |
| `Super+P` | Display panel like Windows `Win+P`: laptop only, duplicate, extend, second screen only. Press again or use the arrows to move, `Enter` to apply, `Esc` to close. A plugged-in monitor gets the last mode and the panel pops up without taking the keyboard (Wayfire; on labwc `Super+P` cycles modes without a panel) |
| `Super+K` | Cast to a wireless display, like `Win+K` (Miracast TVs and projectors, Chromecast) |
| Media keys (headset/keyboard) | Play/pause, next, previous, stop for the player shown in DMS |
| `Super+Shift+R` | Reload labwc config (Wayfire reloads `wayfire.ini` on save) |
| `Super` + left/right drag | Move / resize a window |

Full-screen screenshots are saved to `~/Pictures/Screenshots` and copied to the clipboard.

The Pomodoro timer can also be driven from a terminal or your own keybinds:
`dms ipc call pomodoro toggle` (or `start`, `pause`, `reset`, `skip`, `status`).

## Layout

```
home/.config/labwc/        rc.xml, menu.xml, environment, autostart, outputs.sh
home/.config/wayfire/      wayfire.ini (animations, keybinds), environment, autostart
home/.config/xdg-desktop-portal/  portal backends for both sessions
home/.config/dms/plugins/  altTab, displayMode, smartBarHide, dockPinMatch (daemons), pomodoro (bar widget)
home/.config/xdg-desktop-portal-wlr/  screen-share chooser for Wayfire (xdpw-chooser)
home/.config/flameshot/    screenshot tool settings
home/.local/bin/           labwc-session / wayfire-session (GPU-aware launcher),
                           labwc-dms-theme / wayfire-dms-theme (titlebar colors)
dms/overrides.json         DMS settings applied on top of yours
scripts/ricing-apply-dms   merges overrides.json into the DMS config
system/                    login session entry
wayfire-plugins/          Wayfire plugins built by install.sh into ~/.local/lib/wayfire:
  kde-scale/               "kscale" open/close/minimize animation
  decor-wide/              stock titlebars with 24px resize corners
  window-capture/          lets screen sharing offer single windows
  xwayland-popup-focus/    keeps Zoom's share-toolbar menus open
home/.local/bin/display-mode  Super+P display modes (HDMI/DP, TVs, projectors)
home/.local/bin/display-cast  Super+K wireless display (gnome-network-displays)
home/.local/bin/xdpw-chooser  window/screen picker for screen sharing
home/.local/bin/shot       save the clipboard image to a file
tests/                     rendering-mode detection and Wayfire config tests (run in CI)
assets/                    logo
```

## Rendering modes

`labwc-session --check` (or `wayfire-session --check`) prints the mode it would use and
the environment it sets. Both sessions use the same detection.

| Mode | When | Setup |
|---|---|---|
| `hybrid` | More than one GPU | The GPU behind the built-in display renders; other GPUs with display ports are added for output only (`LABWC_DGPU_DISPLAYS=login` adds them only when a monitor is connected at login, `off` never) |
| `gpu` | One 3D-capable GPU | wlroots defaults |
| `software` | No render node, or only KMS-only drivers (`simpledrm`, `efifb`, `bochs`, `qxl`, `vboxvideo`, ...) | `WLR_RENDERER=pixman`, `LIBGL_ALWAYS_SOFTWARE=1` (llvmpipe), software cursor |

To force a mode, set `LABWC_RENDER_MODE=software` or `LABWC_RENDER_MODE=gpu`, for
example in the `Exec=` line of `/usr/share/wayland-sessions/labwc-hybrid.desktop`. In
software mode everything runs on the CPU. If it feels slow, turn off blur and
animations in DMS settings.

## Wayfire session

Animations and the overview are set in `~/.config/wayfire/wayfire.ini`. Wayfire
applies changes as soon as the file is saved. Useful options:

| Section | Option | Default here |
|---|---|---|
| `[animate]` | `open_animation`, `close_animation`, `minimize_animation` | `kscale` (also `zoom`, `fade`, `fire`, `zap`, `spin`, `squeezimize`, `none`) |
| `[animate]` | `duration` | `220ms` (`kscale` always eases out-cubic) |
| `[grid]` | `type`, `duration` | `crossfade`, `220ms circle` (maximize and snap) |
| `[vswitch]` | `duration` | `0ms` (instant; e.g. `300ms circle` to slide) |
| `[core]` `plugins` | `blur` | off: Wayfire 0.11's blur flickers on translucent windows while typing; add it back to try |

`kscale` comes from a small plugin in `wayfire-plugins/kde-scale`, which `install.sh`
builds into `~/.local/lib/wayfire` (it needs `meson` and the Wayfire headers). Rebuild it
after a Wayfire upgrade by running `./install.sh --no-packages` again. If it is missing,
windows open without animation; set the three `[animate]` options to `zoom` instead.

### Screen sharing, Zoom and external displays

- **Share a single window**, not just a whole screen, in Zoom, browsers and OBS. The
  `window-capture` plugin adds the protocol xdg-desktop-portal-wlr needs, and
  `xdpw-chooser` shows a "Windows / Screens" picker with app icons.
- **Zoom's share toolbar.** Its "More" menu is an X11 popup that Wayfire never focused,
  so it closed the instant it opened. `xwayland-popup-focus` fixes that.
- **Duplicate on TVs and projectors.** Wayfire stretches a mirrored picture to fill the
  other screen. During Duplicate the laptop panel temporarily switches to a resolution
  with the same shape as the external one (16:9 TV, 4:3 projector) and goes back to native
  when you switch mode or unplug. Unplugging while "second screen only" turns the laptop
  panel back on.
- **Wireless displays.** `Super+K` opens GNOME Network Displays: Miracast needs a Wi-Fi
  card with P2P support, Chromecast needs avahi.
- **Window borders** are 6 px wide and the corners grab a resize from 24 px away
  (`decor-wide`, a patched copy of Wayfire 0.11's `decoration`). It needs
  `vulkan-headers` to build. If it does not build, `install.sh` switches `wayfire.ini`
  back to the stock `decoration` plugin.

Wayfire is not heavier than labwc. In a headless test with DMS running and this config,
Wayfire used 140 to 165 MB RSS. labwc in daily use on two monitors uses about 205 MB.

Known limits:

- Wayfire has no ext-workspace protocol, so the DMS workspace widget shows nothing. Use
  `Super+W`, the three-finger swipe, or `Super+Ctrl+Left/Right`.
- Server-side titlebars are square and have no shadow. GTK/libadwaita apps keep their own
  rounded headers.
- The `wayfire-plugins-extra` 0.10 package does not load in Wayfire 0.11 (pixdecor,
  winshadows and others fail with missing symbols), so it is not used.
- The optional `smartBarHide` plugin only reacts to the focused window there, because
  Wayfire does not report workspaces to DMS.

## Notes

- labwc's foreign-toplevel protocol does not report window geometry or workspace.
  Because of that, `smartBarHide` treats a window as belonging to the workspace where it
  was opened or last focused. A normal window dragged under the bar does not hide it.
- Screen sharing uses `xdg-desktop-portal-wlr`, which shares a whole output, not a single
  window.
- On Fedora, Ghostty comes from a community COPR.
