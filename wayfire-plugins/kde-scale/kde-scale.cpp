// kde-scale: a Plasma-style "Scale" window animation for Wayfire's animate plugin.
//
// Windows grow from 80% to full size while fading in, and shrink back to 80%
// while fading out, in place (no sliding towards a panel or dock). Registers
// the effect "kscale"; use it in [animate] open_animation, close_animation
// and minimize_animation. The duration comes from the animate plugin.
#include <wayfire/plugin.hpp>
#include <wayfire/view.hpp>
#include <wayfire/view-transform.hpp>
#include <wayfire/plugins/animate/animate.hpp>
#include <wayfire/plugins/common/shared-core-data.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <memory>

namespace
{
constexpr float START_SCALE = 0.8f;
const std::string TRANSFORMER = "kde-scale-animation";

double out_cubic(double t)
{
    return 1.0 - std::pow(1.0 - t, 3.0);
}

class kscale_animation_t : public wf::animate::animation_base_t
{
    using clock = std::chrono::steady_clock;

    wayfire_view view;
    std::shared_ptr<wf::scene::view_2d_transformer_t> tr;
    int full_ms = 200;
    // shown: 0 = invisible at 80%, 1 = fully visible at 100%
    double from = 0, to = 1, length_ms = 200;
    clock::time_point started;

    double elapsed_fraction() const
    {
        if (length_ms <= 0)
        {
            return 1.0;
        }

        double ms = std::chrono::duration<double, std::milli>(clock::now() - started).count();
        return std::clamp(ms / length_ms, 0.0, 1.0);
    }

    double shown() const
    {
        return from + (to - from) * out_cubic(elapsed_fraction());
    }

    void apply(double s)
    {
        auto node = view->get_transformed_node();
        node->begin_transform_update();
        float scale = START_SCALE + (1.0f - START_SCALE) * (float)s;
        tr->scale_x = scale;
        tr->scale_y = scale;
        tr->alpha   = (float)s;
        node->end_transform_update();
    }

  public:
    void init(wayfire_view view, wf::animation_description_t duration,
        wf::animate::animation_type type) override
    {
        this->view = view;
        full_ms    = std::max(1, duration.length_ms);
        bool showing = type & WF_ANIMATE_SHOWING_ANIMATION;
        from      = showing ? 0.0 : 1.0;
        to        = showing ? 1.0 : 0.0;
        length_ms = full_ms;
        started   = clock::now();

        tr = std::make_shared<wf::scene::view_2d_transformer_t>(view);
        view->get_transformed_node()->add_transformer(tr, wf::TRANSFORMER_2D, TRANSFORMER);
        apply(from);
    }

    bool step() override
    {
        apply(shown());
        return elapsed_fraction() < 1.0;
    }

    void reverse() override
    {
        double now = shown();
        from      = now;
        to        = 1.0 - to;
        length_ms = full_ms * std::abs(to - from);
        started   = clock::now();
    }

    ~kscale_animation_t() override
    {
        if (view && tr)
        {
            view->get_transformed_node()->rem_transformer(tr);
        }
    }
};
}

class kde_scale_plugin_t : public wf::plugin_interface_t
{
    wf::shared_data::ref_ptr_t<wf::animate::animate_effects_registry_t> effects;

  public:
    void init() override
    {
        effects->register_effect("kscale", wf::animate::effect_description_t{
            .generator = [] { return std::make_unique<kscale_animation_t>(); },
            .default_duration = [] { return std::optional<wf::animation_description_t>{}; },
        });
    }

    void fini() override
    {
        effects->unregister_effect("kscale");
    }

    // Running animations hold code from this library; never unload it mid-session.
    bool is_unloadable() override
    {
        return false;
    }
};

DECLARE_WAYFIRE_PLUGIN(kde_scale_plugin_t);
