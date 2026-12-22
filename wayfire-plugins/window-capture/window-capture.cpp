// window-capture: per-window screen capture for Wayfire 0.11.
//
// Implements ext-foreign-toplevel-image-capture-source-v1 on top of wlroots'
// ext-image-copy-capture machinery, so xdg-desktop-portal-wlr can offer
// "share a window" (it enables WINDOW sources as soon as this global exists).
//
// Each captured view gets one capture source. Frames are the view's own
// snapshot (view->take_snapshot(), decorations included), so the stream keeps
// going while the window is covered or on another workspace, and follows
// resizes. The source is torn down on the view's unmap signal, before the view
// can go away, so nothing here ever touches a dead view.

#include <wayfire/plugin.hpp>
#include <wayfire/core.hpp>
#include <wayfire/output.hpp>
#include <wayfire/view.hpp>
#include <wayfire/toplevel-view.hpp>
#include <wayfire/render.hpp>
#include <wayfire/scene-operations.hpp>
#include <wayfire/scene-render.hpp>
#include <wayfire/signal-definitions.hpp>
#include <wayfire/util.hpp>

// Not <wayfire/nonstd/wlroots-full.hpp>: it pulls in wlr/render/vulkan.h,
// which needs vulkan-headers at build time. Same C++ shim as that file.
extern "C" {
#include <drm_fourcc.h>
#include <sys/stat.h>
#include <time.h>
#define static
#include <wlr/types/wlr_compositor.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/render/wlr_texture.h>
#include <wlr/render/drm_format_set.h>
#include <wlr/render/swapchain.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_buffer.h>
#include <wlr/types/wlr_ext_image_capture_source_v1.h>
#include <wlr/types/wlr_ext_image_copy_capture_v1.h>
#include <wlr/interfaces/wlr_ext_image_capture_source_v1.h>
#include <wlr/types/wlr_ext_foreign_toplevel_list_v1.h>
#undef static
}

#include <algorithm>
#include <cstdlib>
#include <map>
#include <memory>

namespace wf::window_capture
{
// Frame pacing: at most one snapshot per tick while a session is running.
static constexpr uint32_t TICK_MS = 33;

class view_capture_t;

// Standard-layout wrapper so the wlroots callbacks can find their owner.
struct source_wrapper_t
{
    wlr_ext_image_capture_source_v1 base;
    view_capture_t *owner;
};

static view_capture_t *owner_of(wlr_ext_image_capture_source_v1 *base)
{
    return reinterpret_cast<source_wrapper_t*>(base)->owner;
}

static void send_frame_done(wlr_surface *surface, int, int, void *data)
{
    wlr_surface_send_frame_done(surface, static_cast<timespec*>(data));
}

class view_capture_t
{
  public:
    using on_gone_t = std::function<void (view_capture_t*)>;

    view_capture_t(wayfire_view view, on_gone_t on_gone) :
        view(view), on_gone(std::move(on_gone))
    {
        wrapper.owner = this;
        wlr_ext_image_capture_source_v1_init(&wrapper.base, &impl);

        on_unmapped = [this] (wf::view_unmapped_signal*) { shutdown(); };
        view->connect(&on_unmapped);
        // The tracker keeps a pointer to the output: rebuild it when the view
        // moves, so an unplugged monitor never leaves it dangling.
        on_set_output = [this] (wf::view_set_output_signal*) { track_damage(); };
        view->connect(&on_set_output);
        track_damage();

        // Constraints must be known before the first session starts.
        snapshot();
    }

    ~view_capture_t()
    {
        // Being destroyed by our owner: it must not be told to forget us
        // (that would hand our own unique_ptr back to it mid-destruction).
        on_gone = nullptr;
        shutdown();
    }

    wlr_ext_image_capture_source_v1 *source()
    {
        return alive ? &wrapper.base : nullptr;
    }

    // Tear down while the view still exists: stops every session (clients get
    // "stopped"), drops the view reference, and lets the plugin forget us.
    void shutdown()
    {
        if (!alive)
        {
            return;
        }

        alive = false;
        tick_timer.disconnect();
        on_unmapped.disconnect();
        on_set_output.disconnect();
        damage_tracker.reset();
        wlr_ext_image_capture_source_v1_finish(&wrapper.base);
        buffer.free();
        view = nullptr;
        if (on_gone)
        {
            on_gone(this);
        }
    }

  private:
    wayfire_view view;
    on_gone_t on_gone;
    source_wrapper_t wrapper{};
    wf::auxilliary_buffer_t buffer;
    std::unique_ptr<wf::scene::render_instance_manager_t> damage_tracker;
    wf::signal::connection_t<wf::view_unmapped_signal> on_unmapped;
    wf::signal::connection_t<wf::view_set_output_signal> on_set_output;
    wf::wl_timer<true> tick_timer;

    bool alive = true;
    bool dirty = true;
    bool frame_wanted   = false; // a session is waiting for a frame
    bool frame_forced   = false; // ... and has damage it has not seen yet
    bool have_frame     = false;
    int sessions_started = 0;

    static const wlr_ext_image_capture_source_v1_interface impl;

    void track_damage()
    {
        damage_tracker.reset();
        if (!alive || !view || !view->get_output())
        {
            return;
        }

        std::vector<wf::scene::node_ptr> nodes{view->get_surface_root_node()};
        damage_tracker = std::make_unique<wf::scene::render_instance_manager_t>(nodes,
            [this] (const wf::regionf_t&) { dirty = true; }, view->get_output());
        dirty = true;
    }

    bool can_render() const
    {
        if (!alive || !view || !view->is_mapped() || !view->get_output())
        {
            return false;
        }

        auto toplevel = wf::toplevel_cast(view);
        return !(toplevel && toplevel->minimized);
    }

    // Render the view into our buffer; update constraints on size change.
    bool snapshot()
    {
        if (!can_render())
        {
            return false;
        }

        view->take_snapshot(buffer);
        dirty = false;
        if (!buffer.get_buffer())
        {
            return false;
        }

        have_frame = true;
        auto size = buffer.get_size();
        if ((uint32_t(size.width) != wrapper.base.width) ||
            (uint32_t(size.height) != wrapper.base.height) ||
            (wrapper.base.shm_formats_len == 0))
        {
            update_constraints();
        }

        return true;
    }

    void update_constraints()
    {
        auto *renderer = wf::get_core().renderer;
        auto& src = wrapper.base;
        auto size = buffer.get_size();
        src.width  = size.width;
        src.height = size.height;

        uint32_t shm_format = DRM_FORMAT_INVALID;
        if (auto *tex = buffer.get_texture())
        {
            shm_format = wlr_texture_preferred_read_format(tex);
        }

        free(src.shm_formats);
        src.shm_formats     = nullptr;
        src.shm_formats_len = 0;
        if (shm_format != DRM_FORMAT_INVALID)
        {
            src.shm_formats    = static_cast<uint32_t*>(calloc(1, sizeof(uint32_t)));
            src.shm_formats[0] = shm_format;
            src.shm_formats_len = 1;
        }

        wlr_drm_format_set_finish(&src.dmabuf_formats);
        src.dmabuf_formats = {};
        // dmabuf: the formats the view's output already renders into (public
        // API has no renderer render-format query), restricted to 8-bit RGB.
        int drm_fd = wlr_renderer_get_drm_fd(renderer);
        wlr_output *output = view->get_output() ? view->get_output()->handle : nullptr;
        struct stat st;
        if ((drm_fd >= 0) && (fstat(drm_fd, &st) == 0) && output && output->swapchain)
        {
            const wlr_drm_format& fmt = output->swapchain->format;
            if ((fmt.format == DRM_FORMAT_XRGB8888) || (fmt.format == DRM_FORMAT_ARGB8888))
            {
                src.dmabuf_device = st.st_rdev;
                for (size_t i = 0; i < fmt.len; i++)
                {
                    wlr_drm_format_set_add(&src.dmabuf_formats, fmt.format, fmt.modifiers[i]);
                }
            }
        }

        wl_signal_emit_mutable(&src.events.constraints_update, nullptr);
    }

    // One pacing step: keep the client drawing, and hand out a frame if a
    // session waits and there is something new (or it missed damage).
    void tick()
    {
        if (!can_render())
        {
            return; // minimized/unmapped: the stream freezes on the last frame
        }

        timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        // Covered or off-workspace windows get no frame callbacks from the
        // output; without these they would stop redrawing.
        if (auto *surface = view->get_wlr_surface())
        {
            wlr_surface_for_each_surface(surface, send_frame_done, &now);
        }

        if (!frame_wanted || !(dirty || frame_forced || !have_frame))
        {
            return;
        }

        if (dirty || !have_frame)
        {
            if (!snapshot())
            {
                return;
            }
        }

        emit_frame();
    }

    void emit_frame()
    {
        frame_wanted = false;
        frame_forced = false;
        pixman_region32_t damage;
        pixman_region32_init_rect(&damage, 0, 0, wrapper.base.width, wrapper.base.height);
        wlr_ext_image_capture_source_v1_frame_event event{};
        event.damage = &damage;
        wl_signal_emit_mutable(&wrapper.base.events.frame, &event);
        pixman_region32_fini(&damage);
    }

    // --- wlr_ext_image_capture_source_v1_interface -----------------------

    static void handle_start(wlr_ext_image_capture_source_v1 *base, bool)
    {
        auto *self = owner_of(base);
        if (!self->alive || (self->sessions_started++ > 0))
        {
            return;
        }

        self->dirty = true;
        self->tick_timer.set_timeout(TICK_MS, [self] ()
        {
            self->tick();
            return true;
        });
    }

    static void handle_stop(wlr_ext_image_capture_source_v1 *base)
    {
        auto *self = owner_of(base);
        self->sessions_started = std::max(0, self->sessions_started - 1);
        if ((self->sessions_started == 0) && self->alive)
        {
            self->tick_timer.disconnect();
        }
    }

    static void handle_request_frame(wlr_ext_image_capture_source_v1 *base, bool schedule)
    {
        auto *self = owner_of(base);
        self->frame_wanted = true;
        self->frame_forced |= schedule;
    }

    static void handle_copy_frame(wlr_ext_image_capture_source_v1 *base,
        wlr_ext_image_copy_capture_frame_v1 *frame,
        wlr_ext_image_capture_source_v1_frame_event*)
    {
        auto *self = owner_of(base);
        if (!self->alive || !self->buffer.get_buffer())
        {
            wlr_ext_image_copy_capture_frame_v1_fail(frame,
                EXT_IMAGE_COPY_CAPTURE_FRAME_V1_FAILURE_REASON_UNKNOWN);
            return;
        }

        // copy_buffer() fails the frame itself on size mismatch (client then
        // reallocates from the new constraints).
        if (wlr_ext_image_copy_capture_frame_v1_copy_buffer(frame,
            self->buffer.get_buffer(), wf::get_core().renderer))
        {
            timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            wlr_ext_image_copy_capture_frame_v1_ready(frame, WL_OUTPUT_TRANSFORM_NORMAL, &now);
        }
    }
};

const wlr_ext_image_capture_source_v1_interface view_capture_t::impl = {
    .start = view_capture_t::handle_start,
    .stop  = view_capture_t::handle_stop,
    .request_frame = view_capture_t::handle_request_frame,
    .copy_frame    = view_capture_t::handle_copy_frame,
    .get_pointer_cursor = nullptr,
};

class window_capture_plugin_t : public wf::plugin_interface_t
{
    wlr_ext_foreign_toplevel_image_capture_source_manager_v1 *manager = nullptr;
    wf::wl_listener_wrapper on_request;
    std::map<wf::view_interface_t*, std::unique_ptr<view_capture_t>> captures;
    wf::wl_idle_call reaper;
    std::vector<std::unique_ptr<view_capture_t>> graveyard;

    // handle->data is set by Wayfire's ext-toplevel plugin; double-check that
    // it still names a live, mapped view before trusting it.
    static wayfire_view view_from_handle(wlr_ext_foreign_toplevel_handle_v1 *handle)
    {
        if (!handle || !handle->data)
        {
            return nullptr;
        }

        for (auto& view : wf::get_core().get_all_views())
        {
            if ((view.get() == handle->data) && view->is_mapped())
            {
                return view;
            }
        }

        return nullptr;
    }

    void forget(view_capture_t *capture)
    {
        for (auto it = captures.begin(); it != captures.end(); ++it)
        {
            if (it->second.get() == capture)
            {
                // Called from inside the capture's own signal handler: free later.
                graveyard.push_back(std::move(it->second));
                captures.erase(it);
                reaper.run_once([this] () { graveyard.clear(); });
                return;
            }
        }
    }

  public:
    void init() override
    {
        manager = wlr_ext_foreign_toplevel_image_capture_source_manager_v1_create(
            wf::get_core().display, 1);
        if (!manager)
        {
            LOGE("window-capture: failed to create the capture source manager");
            return;
        }

        on_request.set_callback([this] (void *data)
        {
            auto *request =
                static_cast<wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request*>(data);
            wlr_ext_image_capture_source_v1 *source = nullptr;
            if (auto view = view_from_handle(request->toplevel_handle))
            {
                auto& capture = captures[view.get()];
                if (!capture)
                {
                    capture = std::make_unique<view_capture_t>(view,
                        [this] (view_capture_t *c) { forget(c); });
                }

                source = capture->source();
            }

            // Must answer synchronously; NULL gives the client an inert source.
            wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request_accept(request, source);
        });
        on_request.connect(&manager->events.new_request);
    }

    void fini() override
    {
        on_request.disconnect();
        captures.clear();
        graveyard.clear();
    }

    // wlroots offers no way to remove this global again.
    bool is_unloadable() override
    {
        return false;
    }
};
}

DECLARE_WAYFIRE_PLUGIN(wf::window_capture::window_capture_plugin_t);
