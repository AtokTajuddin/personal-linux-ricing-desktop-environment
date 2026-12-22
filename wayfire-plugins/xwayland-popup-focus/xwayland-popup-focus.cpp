// xwayland-popup-focus: keep X11 popup menus opened from unfocusable windows alive.
//
// Zoom's screen-share toolbar is an override-redirect TOOLTIP window. Wayfire
// never gives such windows keyboard focus, so clicking the toolbar leaves focus
// on the shared app. Zoom then opens its "More" menu and sets X focus on it;
// wlroots only lets an X client move focus inside the client that already holds
// compositor focus, so it pulls focus back and Zoom closes the menu instantly.
//
// Fix: when the user presses a button on such a window, give compositor focus
// (without raising anything) to a regular window of the same X11 client. The
// client may then focus its own menu, and clicking elsewhere still closes it.
#include <wayfire/core.hpp>
#include <wayfire/plugin.hpp>
#include <wayfire/seat.hpp>
#include <wayfire/signal-definitions.hpp>
#include <wayfire/toplevel-view.hpp>
#include <wayfire/view-helpers.hpp>
#include <wayfire/view.hpp>
#include <wayfire/plugins/common/util.hpp>

extern "C" {
#define static
#define class class_t
#include <wlr/types/wlr_pointer.h>
#include <wlr/xwayland/xwayland.h>
#undef class
#undef static
}

namespace
{
wlr_xwayland_surface *xsurface_of(wayfire_view view)
{
    wlr_surface *surface = view ? view->get_wlr_surface() : nullptr;
    return surface ? wlr_xwayland_surface_try_from_wlr_surface(surface) : nullptr;
}

/* An override-redirect window that wants input but that Wayfire will not focus. */
wlr_xwayland_surface *unfocusable_input_window(wayfire_view view)
{
    if (!view || !view->is_mapped() || view->get_keyboard_focus_surface())
    {
        return nullptr;
    }

    wlr_xwayland_surface *xs = xsurface_of(view);
    if (!xs || !xs->override_redirect || (xs->pid <= 0) ||
        (wlr_xwayland_surface_icccm_input_model(xs) == WLR_ICCCM_INPUT_MODEL_NONE))
    {
        return nullptr;
    }

    return xs;
}

bool belongs_to(wayfire_view view, pid_t pid)
{
    wlr_xwayland_surface *xs = xsurface_of(view);
    return xs && (xs->pid == pid);
}

/* The most recently focused regular window of the client, preferring the same output. */
wayfire_view focus_target(pid_t pid, wf::output_t *output)
{
    wayfire_view best = nullptr;
    bool best_same_output = false;
    uint64_t best_ts = 0;
    for (auto& view : wf::get_core().get_all_views())
    {
        auto toplevel = wf::toplevel_cast(view);
        wlr_xwayland_surface *xs = xsurface_of(view);
        if (!toplevel || toplevel->minimized || !view->is_mapped() ||
            !view->get_keyboard_focus_surface() || !view->get_output() ||
            !xs || xs->override_redirect || (xs->pid != pid))
        {
            continue;
        }

        const bool same_output = (view->get_output() == output);
        const uint64_t ts = wf::get_focus_timestamp(view);
        if (!best || (same_output && !best_same_output) ||
            ((same_output == best_same_output) && (ts > best_ts)))
        {
            best = view;
            best_same_output = same_output;
            best_ts = ts;
        }
    }

    return best;
}
}

class xwayland_popup_focus_t : public wf::plugin_interface_t
{
    wf::signal::connection_t<wf::input_event_signal<wlr_pointer_button_event>> on_button =
        [] (wf::input_event_signal<wlr_pointer_button_event> *ev)
    {
        if (ev->event->state != WL_POINTER_BUTTON_STATE_PRESSED)
        {
            return;
        }

        wayfire_view clicked = wf::get_core().get_cursor_focus_view();
        wlr_xwayland_surface *xs = unfocusable_input_window(clicked);
        if (!xs || belongs_to(wf::get_core().seat->get_active_view(), xs->pid))
        {
            return;
        }

        if (wayfire_view target = focus_target(xs->pid, clicked->get_output()))
        {
            wf::get_core().seat->focus_view(target);
        }
    };

  public:
    void init() override
    {
        wf::get_core().connect(&on_button);
    }

    void fini() override
    {
        on_button.disconnect();
    }
};

DECLARE_WAYFIRE_PLUGIN(xwayland_popup_focus_t);
