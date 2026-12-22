#!/usr/bin/env python3
"""Window used by the window-capture tests (app_id wc.test, title "wc-test").

Signals: USR1 = grow to 900x600, USR2 = minimize, TERM = close the window.
"""
import signal
import gi
gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, GLib

app = Gtk.Application(application_id="wc.test")


def activate(app):
    win = Gtk.ApplicationWindow(application=app, title="wc-test")
    win.set_default_size(400, 300)
    area = Gtk.DrawingArea()

    tick = [0]

    def draw(_area, cr, w, h):
        # Red dominant, green channel pulsing so every frame differs.
        cr.set_source_rgb(0.9, 0.1 + 0.1 * (tick[0] % 2), 0.2)
        cr.paint()

    def animate():
        tick[0] += 1
        area.queue_draw()
        return True

    area.set_draw_func(draw)
    GLib.timeout_add(100, animate)
    win.set_child(area)
    win.present()
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1,
                         lambda: (win.set_default_size(900, 600), True)[1])
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR2,
                         lambda: (win.minimize(), True)[1])
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM,
                         lambda: (win.destroy(), False)[1])


app.connect("activate", activate)
app.run(None)
