# Wayfire Window Share Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Per-window screen sharing in the Wayfire session via a custom plugin + GNOME-style chooser.

**Architecture:** Wayfire plugin exposes `ext_foreign_toplevel_image_capture_source_manager_v1` backed by
`view->take_snapshot()`; xdpw (unchanged) turns it into PipeWire; a GTK4/Adw dmenu-protocol chooser picks the source.

**Tech Stack:** C++17 Wayfire 0.11 plugin API, wlroots 0.20, meson; Python 3 + GTK 4.24 + libadwaita 1.10.

**Spec:** `docs/superpowers/specs/2026-12-17-wayfire-window-share-design.md`

## Global Constraints

- Wayfire 0.11.0, wlroots 0.20 (`-DWLR_USE_UNSTABLE -DWAYFIRE_PLUGIN`), install to `~/.local/lib/wayfire`, loaded by absolute path.
- Protocol version 1. Frame cap 30 fps.
- Never touch a view after its `unmapped` signal.
- No live-session load before the headless test passes. No git commit/push without the user's explicit word.
- Chooser copy in Indonesian: tabs "Layar" / "Jendela", buttons "Batal" / "Bagikan".

## Review Focus

- Shared window closed mid-stream → share ends, compositor alive (Task 2 headless test `close-while-capturing`).
- Window resized mid-stream → new buffer size sent, no crash (Task 2 `resize-while-capturing`).
- Window minimized / on other workspace → no crash, frames freeze/continue (Task 2 `minimize-while-capturing`).
- Two clients capturing the same window → one shared source, both get frames (Task 2 `two-sessions`).
- Chooser started without Wayfire IPC reachable → still lists windows with generic icon (Task 3 test).

---

### Task 1: Plugin skeleton — global + inert/accepted sources + IPC list

**Files:**
- Create: `wayfire-plugins/window-capture/meson.build`, `wayfire-plugins/window-capture/window-capture.cpp`
- Test: `tests/window-capture/run-headless.sh`, `tests/window-capture/capture-client.py`

**Interfaces:**
- Produces: global `ext_foreign_toplevel_image_capture_source_manager_v1` v1; IPC `window-capture/list` → `{"windows":[{"identifier":str,"app_id":str,"title":str}]}`.

- [ ] Step 1: `run-headless.sh` starts nested Wayfire (`WLR_BACKENDS=headless`, `WLR_RENDER_DRM_DEVICE=/dev/dri/renderD129`, fake HOME, short runtime dir, `dbus-run-session`) with plugins `ipc ext-toplevel <abs .so>` and one test client window; prints registry globals. Assert global present.
- [ ] Step 2: Run → FAIL (global absent).
- [ ] Step 3: Implement plugin init: create manager, listen `new_request`, IPC method via `wf::shared_data::ref_ptr_t<wf::ipc::method_repository_t>`; `is_unloadable()` false.
- [ ] Step 4: Run → global present, IPC list returns the test window.

### Task 2: view_source — snapshot frames, resize, close safety

**Files:**
- Modify: `wayfire-plugins/window-capture/window-capture.cpp`
- Test: `tests/window-capture/capture-client.py` (pure-python Wayland client over the raw socket is too heavy → use `pywayland` if present, else a tiny C client `tests/window-capture/capture-client.c` built with wayland-scanner)

**Interfaces:**
- Consumes: Task 1 manager + IPC.
- Produces: client-visible behaviour per protocol: `buffer_size`, `shm_format`, `dmabuf_*`, `done`; frames `ready`; session `stopped` on window close.

- [ ] Step 1: Client test modes: `capture N` (N shm frames, print size + non-zero pixel count), `close-while-capturing`, `resize-while-capturing`, `minimize-while-capturing`, `two-sessions`.
- [ ] Step 2: Run → FAIL (source inert, no constraints).
- [ ] Step 3: Implement `view_source` (custom `wlr_ext_image_capture_source_v1_interface`: start/stop/request_frame/copy_frame), constraints from aux-buffer texture + renderer DRM formats, damage via `render_instance_manager_t`, 30 fps timer, `frame_done` to view surfaces, destroy on `view_unmapped_signal`.
- [ ] Step 4: Run all modes → frames have content; size changes after resize; `stopped` after close and nested Wayfire still alive (IPC ping works).

### Task 3: Chooser + xdpw config

**Files:**
- Modify: `~/.local/bin/xdpw-chooser` (repo copy: `home/.local/bin/xdpw-chooser`), `~/.config/xdg-desktop-portal-wlr/wayfire` (repo: `home/.config/xdg-desktop-portal-wlr/wayfire`)
- Test: `tests/window-capture/chooser-test.sh`

**Interfaces:**
- Consumes: IPC `window-capture/list`; xdpw dmenu labels `Monitor: <name> <desc>` / `Window: <title> (<identifier>)`.
- Produces: one label on stdout or nothing.

- [ ] Step 1: `chooser-test.sh`: stdin with only one `Monitor:` line → prints it without UI; `--self-test` parse of mixed labels → groups correctly, identifier extracted from last `(...)`, IPC failure → generic icon.
- [ ] Step 2: Run → FAIL.
- [ ] Step 3: Implement Python GTK4/Adw chooser (`--self-test` mode for parsing logic); config `chooser_type=dmenu`.
- [ ] Step 4: Run → PASS.

### Task 4: Live install + end-to-end

- [ ] Step 1: Install .so, append absolute path to `plugins =` in `~/.config/wayfire/wayfire.ini` (backup first) — only when user is not in a meeting.
- [ ] Step 2: Portal test script (scratch `sc_test.py`, types=2) → `AvailableSourceTypes` = 3 and `Start` returns a stream.
- [ ] Step 3: User tries Zoom window share; closing shared window keeps session alive.
- [ ] Step 4: install.sh builds window-capture like kde-scale; memory updated.
