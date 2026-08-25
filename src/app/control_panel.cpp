#include "app/control_panel.h"

#include <SDL3/SDL.h>

#include <RmlUi/Core.h>

#include <format>
#include <memory>
#include <print>

#include "RmlUi_Platform_SDL.h"
#include "app/rml_renderer.h"

namespace ffa::app {

class ControlPanel::Impl {
  public:
    SDL_Window* window = nullptr;
    std::unique_ptr<SystemInterface_SDL> system;
    std::unique_ptr<RmlRenderer> renderer;
    Rml::Context* context          = nullptr;
    Rml::ElementDocument* document = nullptr;
    Rml::ElementDocument* hud      = nullptr;
    Rml::DataModelHandle model;
    bool initialized = false;
    int width        = 0;
    int height       = 0;
};

ControlPanel::ControlPanel() = default;

ControlPanel::~ControlPanel() {
    if (!impl_) return;
    if (impl_->context) Rml::RemoveContext(impl_->context->GetName());
    if (impl_->initialized) Rml::Shutdown();
}

bool ControlPanel::open(SDL_Window* window, SDL_Renderer* renderer, const std::filesystem::path& data_dir,
                        ControlState& state, std::string& error) {
    impl_         = std::make_unique<Impl>();
    impl_->window = window;
    impl_->system = std::make_unique<SystemInterface_SDL>();
    impl_->system->SetWindow(window);
    impl_->renderer = std::make_unique<RmlRenderer>(renderer);
    Rml::SetSystemInterface(impl_->system.get());
    Rml::SetRenderInterface(impl_->renderer.get());
    if (!Rml::Initialise()) {
        error = "RmlUi failed to initialise";
        return false;
    }
    impl_->initialized = true;

    int width      = 0;
    int height     = 0;
    const bool got = SDL_GetRenderLogicalPresentation(renderer, &width, &height, nullptr);
    impl_->width   = width;
    impl_->height  = height;
    impl_->context = Rml::CreateContext("controls", {width, height});
    if (!impl_->context) {
        error = "RmlUi failed to create the controls context";
        return false;
    }

    const auto font = data_dir / "LatoLatin-Regular.ttf";
    if (!Rml::LoadFontFace(font.string())) {
        error = std::format("RmlUi could not load {}", font.string());
        return false;
    }

    auto constructor = impl_->context->CreateDataModel("controls");
    if (!constructor) {
        error = "RmlUi could not create the controls data model";
        return false;
    }
    constructor.Bind("dx_colours", &state.dx_colours);
    constructor.Bind("camera_mode", &state.camera_mode);
    constructor.Bind("camera_yaw", &state.camera_yaw);
    constructor.Bind("camera_pitch", &state.camera_pitch);
    constructor.Bind("camera_distance", &state.camera_distance);
    constructor.Bind("ambient_occlusion", &state.look.ambient_occlusion);
    constructor.Bind("directional", &state.look.directional);
    constructor.Bind("fog", &state.look.fog);
    constructor.Bind("contact_shadows", &state.look.contact_shadows);
    constructor.Bind("cast_shadows", &state.look.cast_shadows);
    constructor.Bind("grade_enabled", &state.grade.enabled);
    constructor.Bind("focus_centre", &state.grade.focus_centre);
    constructor.Bind("focus_half", &state.grade.focus_half);
    constructor.Bind("blur_radius", &state.grade.blur_radius);
    constructor.Bind("bloom", &state.grade.bloom);
    constructor.Bind("vignette", &state.grade.vignette);
    constructor.Bind("hud_hp", &state.hud.hp);
    constructor.Bind("hud_max_hp", &state.hud.max_hp);
    constructor.Bind("hud_mana", &state.hud.mana);
    constructor.Bind("hud_max_mana", &state.hud.max_mana);
    constructor.Bind("hud_level", &state.hud.level);
    constructor.Bind("hud_stamina", &state.hud.stamina);
    constructor.Bind("hud_power", &state.hud.power);
    constructor.Bind("hud_wisdom", &state.hud.wisdom);
    impl_->model = constructor.GetModelHandle();

    impl_->document = impl_->context->LoadDocument((data_dir / "controls.rml").string());
    if (!impl_->document) {
        error = std::format("RmlUi could not load {}", (data_dir / "controls.rml").string());
        return false;
    }
    // The panel is summoned, not permanently overlaid. Escape's first press must SHOW it; starting
    // visible made the first press hide a panel the user had never seen.
    impl_->document->Hide();

    // The status readout is the diorama's always-on HUD: the same data model, a second document.
    impl_->hud = impl_->context->LoadDocument((data_dir / "hud.rml").string());
    if (!impl_->hud) {
        error = std::format("RmlUi could not load {}", (data_dir / "hud.rml").string());
        return false;
    }
    // RmlUi loads every document hidden; the readout is always-on in the diorama view.
    impl_->hud->Show();
    impl_->context->Update();
    if (Rml::Element* body = impl_->document->GetChild(0)) {}
    if (Rml::Element* el = impl_->document->GetElementById("panel")) { const float offset = el->GetAbsoluteLeft(); }
    if (Rml::Element* el = impl_->hud->GetElementById("hud")) { const float offset = el->GetAbsoluteLeft(); }
    return true;
}

bool ControlPanel::process_event(SDL_Event& event) {
    if (!impl_ || !visible()) return false;
    SDL_ConvertEventToRenderCoordinates(SDL_GetRenderer(impl_->window), &event);
    return !RmlSDL::InputEventHandler(impl_->context, impl_->window, event);
}

void ControlPanel::render(int width, int height) {
    if (!impl_ || !impl_->hud) return;
    if (width != impl_->width || height != impl_->height) {
        impl_->width  = width;
        impl_->height = height;
        impl_->context->SetDimensions({width, height});
    }
    impl_->model.DirtyAllVariables();
    impl_->context->Update();
    SDL_SetRenderViewport(SDL_GetRenderer(impl_->window), nullptr);
    impl_->context->Render();
    SDL_SetRenderClipRect(SDL_GetRenderer(impl_->window), nullptr);
}

void ControlPanel::toggle() {
    if (!impl_ || !impl_->document) return;
    if (impl_->document->IsVisible()) impl_->document->Hide();
    else impl_->document->Show();
}

bool ControlPanel::visible() const { return impl_ && impl_->document && impl_->document->IsVisible(); }

} // namespace ffa::app
