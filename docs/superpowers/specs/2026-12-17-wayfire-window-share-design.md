# Wayfire window sharing (GNOME-style) — design

Date: 2026-12-17 · Status: approved by user ("gas execute buat")

## Intent

Share a single application window in Zoom (and any portal client: Firefox, Chrome, OBS)
from the Wayfire + DMS session, without switching to Plasma. Today only whole-screen
sharing works: Wayfire 0.11 lacks the `ext_foreign_toplevel_image_capture_source_manager_v1`
protocol, so xdg-desktop-portal-wlr reports `AvailableSourceTypes = 1` (monitor only).

## How GNOME does it (the model)

xdg-desktop-portal-gnome shows a dialog with "Entire screen" / "Window" tabs, each window
listed with app icon + title. On "Share", Mutter itself records that one window: the stream
keeps going when the window is covered or on another workspace, follows resizes, and the
cursor shows when it is over the window. Minimized windows freeze on their last frame.

## Goals

- Window tab in the share flow; the chosen window is streamed on its own.
- Stream continues while the window is covered or on another workspace.
- Stream size follows window resizes; decorations (decorwide titlebar) included.
- Closing the shared window ends the share cleanly — Wayfire must not crash.
- Minimized window: stream freezes on the last frame.
- Screen sharing keeps working as now (incl. single-monitor auto-pick).
- GNOME-like chooser dialog, dark, matching the rice.

## Non-goals

- Own portal backend / restore tokens (xdpw stays).
- Region sharing, window thumbnails in the chooser.
- Cursor capture beyond what the window snapshot shows (cursor is a hardware plane on
  the output, not part of the view; v1 ships without cursor in window streams — see
  "Left to the builder").

## Anti-goals

- Anything that can take the session down during a meeting. Every build is tested in a
  headless nested Wayfire before touching the live session.

## Approaches considered

1. **Own Wayfire plugin implementing the standard protocol + keep xdpw + own chooser** —
   picked. Small surface: wlroots already ships the protocol global and the copy-capture
   session machinery; Wayfire 0.11 already has `view->take_snapshot()` (renders the view
   incl. decorations into an aux buffer) and `ext-toplevel` sets `handle->data = view`.
   xdpw 0.8.4 enables WINDOW automatically once the global exists.
2. **GNOME-faithful: own portal backend + plugin pushing PipeWire directly (Mutter style)** —
   rejected: replaces a working xdpw, several times the code, no user-visible gain.
3. **Adopt soreau/wf-copy-capture** — rejected: user asked for a custom build; it has an
   open "Wayfire crashes when the shared window closes" issue.

## Design

### Part A — Wayfire plugin `window-capture` (`wayfire-plugins/window-capture/`)

- Creates `wlr_ext_foreign_toplevel_image_capture_source_manager_v1` (v1) on init.
- `new_request`: `view = handle->data` (set by `ext-toplevel`); if null/unmapped → accept
  with nothing (inert source via `wlr_ext_image_capture_source_v1_create_resource(NULL…)`).
  Otherwise find-or-create one `view_source` per view and accept.
- `view_source` = custom `wlr_ext_image_capture_source_v1` impl:
  - holds `wayfire_view` only while mapped; listens to the view's `unmapped` signal and
    destroys itself immediately (finish → wlroots stops all sessions), so nothing ever
    touches a dead view (the wf-copy-capture crash).
  - constraints: size = snapshot size (bbox × output scale); shm format = texture's
    preferred read format; dmabuf = renderer DRM device + ARGB8888/XRGB8888 render
    formats. Re-sent when the size changes.
  - frames: damage-driven. A render-instance manager on the view's root node marks dirty
    on damage; while a session is started, a timer (cap 30 fps) snapshots dirty views,
    emits `events.frame` with full damage, and `copy_frame` blits into the client buffer
    with `wlr_ext_image_copy_capture_frame_v1_copy_buffer` + `_ready`.
  - covered/off-workspace windows: after each capture, send `frame_done` to the view's
    surfaces so clients keep drawing.
  - minimized: skip snapshots (stream freezes).
- IPC method `window-capture/list` → `[{identifier, app_id, title}]` (exact mapping for
  the chooser's icons).
- `is_unloadable() = false` (wlroots offers no clean global teardown).
- Built/installed like kde-scale/decorwide: meson → `~/.local/lib/wayfire`, absolute path
  in `plugins =`. Rebuild on Wayfire upgrades.

### Part B — Chooser `xdpw-chooser` (GTK4 + libadwaita, Python)

- xdpw config switches to `chooser_type=dmenu`; xdpw writes one label per line on stdin
  (`Monitor: <name> <desc>` / `Window: <title> (<identifier>)`), expects the chosen label
  on stdout; empty output = cancel.
- Dialog: Adw dark, tabs "Layar" / "Jendela", rows with app icon (from app_id via
  `Gio.DesktopAppInfo`, mapped through `window-capture/list`) + title + app name;
  "Batal" / "Bagikan"; double-click or Enter shares; Esc cancels.
- Only monitors offered (screen-only request) and exactly one monitor → print it, no dialog
  (keeps today's behaviour).
- Wayfire socket: `$WAYFIRE_SOCKET`, else `$XDG_RUNTIME_DIR/wayfire-$WAYLAND_DISPLAY-*.socket`;
  if IPC fails, rows fall back to a generic icon.

## Verification

- Headless nested Wayfire (renderD129, fake HOME, own runtime dir) with the plugin:
  registry shows the global; portal-free test client captures a window via
  ext-image-copy-capture; resize; close window while capturing → compositor survives.
- Live: portal `AvailableSourceTypes` = 3; Zoom share window works; closing the shared
  window ends the share without crash.

## Left to the builder

- Cursor in window streams (v1 without; revisit if user asks).
- Exact frame pacing numbers.
