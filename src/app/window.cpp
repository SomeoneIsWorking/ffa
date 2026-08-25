#include "app/window.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <format>

#include "app/control_panel.h"
#include "core/png.h"
#include "gb/machine.h"
#include "lucent/log.h"

namespace ffa::app {
namespace {

// The Game Boy's real frame rate. Rounding this to 60 drifts about four frames a minute, which is
// audible once there is audio and visible against a recorded input log.
constexpr double kFrameSeconds = 1.0 / 59.727500569606;

struct KeyBinding {
    SDL_Scancode key;
    gb::Button button;
};

constexpr KeyBinding kBindings[] = {
    {SDL_SCANCODE_UP, gb::Button::kUp},
    {SDL_SCANCODE_W, gb::Button::kUp},
    {SDL_SCANCODE_DOWN, gb::Button::kDown},
    {SDL_SCANCODE_S, gb::Button::kDown},
    {SDL_SCANCODE_LEFT, gb::Button::kLeft},
    {SDL_SCANCODE_A, gb::Button::kLeft},
    {SDL_SCANCODE_RIGHT, gb::Button::kRight},
    {SDL_SCANCODE_D, gb::Button::kRight},
    {SDL_SCANCODE_Z, gb::Button::kA},
    {SDL_SCANCODE_RETURN, gb::Button::kA},
    {SDL_SCANCODE_X, gb::Button::kB},
    {SDL_SCANCODE_BACKSPACE, gb::Button::kB},
    // TAB is NOT a Select binding: it switches the view, and having it do both meant every
    // view change also pressed Select in the game. Right Shift is Select.
    {SDL_SCANCODE_RSHIFT, gb::Button::kSelect},
    {SDL_SCANCODE_LSHIFT, gb::Button::kStart},
    {SDL_SCANCODE_SPACE, gb::Button::kStart},
};

constexpr gb::Button kAllButtons[] = {gb::Button::kRight, gb::Button::kLeft, gb::Button::kUp,     gb::Button::kDown,
                                      gb::Button::kA,     gb::Button::kB,    gb::Button::kSelect, gb::Button::kStart};

} // namespace

Window::Window() = default;

WindowExtent default_window_extent(int vertical_scale) {
    constexpr int kAspectWidth  = 16;
    constexpr int kAspectHeight = 9;
    const int height            = gb::kScreenH * std::max(1, vertical_scale);
    return {height * kAspectWidth / kAspectHeight, height};
}

Window::~Window() {
    controls_.reset();
    if (alt_texture_) SDL_DestroyTexture(alt_texture_);
    if (texture_) SDL_DestroyTexture(texture_);
    if (renderer_) SDL_DestroyRenderer(renderer_);
    if (window_) SDL_DestroyWindow(window_);
}

bool Window::enable_controls(ControlState& state, const std::filesystem::path& data_dir, std::string& error) {
    auto panel = std::make_unique<ControlPanel>();
    if (!panel->open(window_, renderer_, data_dir, state, error)) return false;
    controls_ = std::move(panel);
    return true;
}

bool Window::open(const std::string& title, const WindowOptions& opts, std::string& error) {
    opts_                     = opts;
    const WindowExtent extent = default_window_extent(opts.scale);

    if (!SDL_CreateWindowAndRenderer(title.c_str(), extent.width, extent.height, SDL_WINDOW_RESIZABLE, &window_,
                                     &renderer_)) {
        error = std::format("SDL_CreateWindowAndRenderer failed: {}", SDL_GetError());
        return false;
    }
    SDL_SetRenderVSync(renderer_, opts.vsync ? 1 : 0);

    texture_ =
        SDL_CreateTexture(renderer_, SDL_PIXELFORMAT_RGBA32, SDL_TEXTUREACCESS_STREAMING, gb::kScreenW, gb::kScreenH);
    if (!texture_) {
        error = std::format("SDL_CreateTexture failed: {}", SDL_GetError());
        return false;
    }
    // Nearest neighbour: this is a 160x144 picture and any smoothing is a lie about the pixels.
    SDL_SetTextureScaleMode(texture_, SDL_SCALEMODE_NEAREST);
    // Letterbox rather than stretch, so the aspect ratio survives a resize.
    SDL_SetRenderLogicalPresentation(renderer_, gb::kScreenW, gb::kScreenH, SDL_LOGICAL_PRESENTATION_INTEGER_SCALE);
    showing_alt_ = opts.start_in_diorama;
    return true;
}

bool Window::output_size(int& width, int& height) const {
    return renderer_ && SDL_GetRenderOutputSize(renderer_, &width, &height);
}

ButtonMask Window::poll_keyboard() const {
    const bool* keys = SDL_GetKeyboardState(nullptr);
    ButtonMask mask  = 0;
    for (const auto& b : kBindings) {
        if (keys[b.key]) mask |= static_cast<ButtonMask>(1u << static_cast<int>(b.button));
    }

    // Any connected gamepad, first one wins.
    int count = 0;
    if (SDL_JoystickID* pads = SDL_GetGamepads(&count)) {
        if (count > 0) {
            if (SDL_Gamepad* pad = SDL_GetGamepadFromID(pads[0])) {
                auto held = [&](SDL_GamepadButton gb_btn, gb::Button out) {
                    if (SDL_GetGamepadButton(pad, gb_btn)) mask |= static_cast<ButtonMask>(1u << static_cast<int>(out));
                };
                held(SDL_GAMEPAD_BUTTON_DPAD_UP, gb::Button::kUp);
                held(SDL_GAMEPAD_BUTTON_DPAD_DOWN, gb::Button::kDown);
                held(SDL_GAMEPAD_BUTTON_DPAD_LEFT, gb::Button::kLeft);
                held(SDL_GAMEPAD_BUTTON_DPAD_RIGHT, gb::Button::kRight);
                held(SDL_GAMEPAD_BUTTON_SOUTH, gb::Button::kA);
                held(SDL_GAMEPAD_BUTTON_EAST, gb::Button::kB);
                held(SDL_GAMEPAD_BUTTON_BACK, gb::Button::kSelect);
                held(SDL_GAMEPAD_BUTTON_START, gb::Button::kStart);
            }
        }
        SDL_free(pads);
    }
    return mask;
}

void Window::apply(gb::Machine& machine, ButtonMask mask) {
    for (const auto b : kAllButtons) { machine.set_button(b, (mask & (1u << static_cast<int>(b))) != 0); }
}

void Window::request_quit(std::string reason) {
    if (quit_reason_.empty()) quit_reason_ = std::move(reason);
}

void Window::present(const gb::Machine& machine) {
    int logical_w = gb::kScreenW;
    int logical_h = gb::kScreenH;
    if (showing_alt_ && alt_view_) {
        int w = 0, h = 0;
        const auto pixels = alt_view_(w, h);
        if (!pixels.empty() && w > 0 && h > 0) {
            if (!alt_texture_ || w != alt_w_ || h != alt_h_) {
                if (alt_texture_) SDL_DestroyTexture(alt_texture_);
                alt_texture_ = SDL_CreateTexture(renderer_, SDL_PIXELFORMAT_RGBA32, SDL_TEXTUREACCESS_STREAMING, w, h);
                SDL_SetTextureScaleMode(alt_texture_, SDL_SCALEMODE_LINEAR);
                alt_w_ = w;
                alt_h_ = h;
            }
            SDL_UpdateTexture(alt_texture_, nullptr, pixels.data(), w * sizeof(std::uint32_t));
            // The diorama has its own aspect; drop the Game Boy letterbox while it is shown.
            SDL_SetRenderLogicalPresentation(renderer_, w, h, SDL_LOGICAL_PRESENTATION_LETTERBOX);
            SDL_RenderClear(renderer_);
            SDL_RenderTexture(renderer_, alt_texture_, nullptr, nullptr);
            logical_w = w;
            logical_h = h;
            if (controls_) controls_->render(logical_w, logical_h);
            // The automated run's evidence is the WINDOW's final presented frame — diorama and
            // RmlUi overlays together — not the machine framebuffer, which is the 2D oracle view.
            if (opts_.max_frames > 0 && frame_ + 1 == opts_.max_frames) capture_window(w, h);
            SDL_RenderPresent(renderer_);
            return;
        }
        // Fall through to the reference picture rather than presenting nothing.
    }
    SDL_SetRenderLogicalPresentation(renderer_, gb::kScreenW, gb::kScreenH, SDL_LOGICAL_PRESENTATION_INTEGER_SCALE);
    const auto fb = machine.framebuffer();
    SDL_UpdateTexture(texture_, nullptr, fb.data(), gb::kScreenW * sizeof(std::uint32_t));
    SDL_RenderClear(renderer_);
    SDL_RenderTexture(renderer_, texture_, nullptr, nullptr);
    // Controls belong to the diorama, never to the reference image.
    SDL_RenderPresent(renderer_);
}

void Window::take_screenshot(const gb::Machine& machine) {
    const auto dir = opts_.screenshot_dir.empty() ? std::filesystem::path("scratch/screenshots") : opts_.screenshot_dir;
    const auto path = dir / std::format("shot-{:04}.png", screenshot_index_++);
    std::string err;
    if (ffa::write_png(path, machine.framebuffer(), gb::kScreenW, gb::kScreenH, err))
        lucent::info("app", "screenshot {}", path.string());
    else lucent::error("app", "screenshot: {}", err);
}

void Window::capture_window(int width, int height) {
    SDL_Surface* surface = SDL_RenderReadPixels(renderer_, nullptr);
    if (surface == nullptr) {
        lucent::error("app", "window capture: {}", SDL_GetError());
        return;
    }
    const auto dir = opts_.screenshot_dir.empty() ? std::filesystem::path("scratch/screenshots") : opts_.screenshot_dir;
    const auto path = dir / "window-final.png";
    std::string err;
    bool wrote = false;
    if (surface->format == SDL_PIXELFORMAT_RGBA32 && surface->pitch == width * 4) {
        const auto* pixels = static_cast<const std::uint32_t*>(surface->pixels);
        wrote = ffa::write_png(path, {pixels, static_cast<std::size_t>(width) * height}, width, height, err);
    } else {
        err = std::format("unexpected surface format {} pitch {}", static_cast<int>(surface->format), surface->pitch);
    }
    SDL_DestroySurface(surface);
    if (wrote) lucent::info("app", "window capture {}", path.string());
    else lucent::error("app", "window capture: {}", err);
}

void Window::run(gb::Machine& machine, const InputLog* replay, const FrameHook& on_frame) {
    lucent::info("app", "controls: arrows/WASD move · Z or Enter = A · X or Backspace = B · "
                        "Space or LShift = Start · Tab or RShift = Select");
    lucent::info("app", "hotkeys: TAB switch view (2D / diorama) · Esc or F1 controls · F5 save state · "
                        "F9 load state · F2 screenshot · P pause · close window to quit");
    if (key_hook_)
        lucent::info("app", "camera (diorama view): C cycle room/follow/first-person · Q/E turn · "
                            "R/F tilt · -/= zoom · 0 reset");
    if (replay) lucent::info("app", "REPLAYING an input log — the keyboard does not drive the game");

    bool running                = true;
    std::uint64_t next_frame_ns = SDL_GetTicksNS();
    std::uint64_t total_work_ns = 0;
    std::uint64_t max_work_ns   = 0;
    int measured_frames         = 0;
    int missed_frames           = 0;

    while (running) {
        const std::uint64_t work_started_ns = SDL_GetTicksNS();
        SDL_Event ev;
        while (SDL_PollEvent(&ev)) {
            if (ev.type == SDL_EVENT_QUIT) running = false;
            if (ev.type == SDL_EVENT_KEY_DOWN) {
                std::string err;
                switch (ev.key.scancode) {
                case SDL_SCANCODE_ESCAPE:
                    if (controls_) controls_->toggle();
                    break;
                case SDL_SCANCODE_F1:
                    if (controls_) controls_->toggle();
                    break;
                case SDL_SCANCODE_F5:
                    if (opts_.state_path.empty()) lucent::warn("app", "no --state path given, nothing to save to");
                    else if ((state_save_hook_ && state_save_hook_(opts_.state_path, err)) ||
                             (!state_save_hook_ && machine.save_state(opts_.state_path, err)))
                        lucent::info("app", "saved state at frame {} -> {}", frame_, opts_.state_path.string());
                    else lucent::error("app", "{}", err);
                    break;
                case SDL_SCANCODE_F9:
                    if (opts_.state_path.empty()) lucent::warn("app", "no --state path given, nothing to load from");
                    else if ((state_load_hook_ && state_load_hook_(opts_.state_path, err)) ||
                             (!state_load_hook_ && machine.load_state(opts_.state_path, err))) {
                        if (state_loaded_hook_) state_loaded_hook_();
                        lucent::info("app", "state restored");
                    } else lucent::error("app", "{}", err);
                    break;
                case SDL_SCANCODE_F2: take_screenshot(machine); break;
                case SDL_SCANCODE_TAB:
                    if (!alt_view_) {
                        lucent::warn("app", "no diorama available in this run");
                    } else {
                        showing_alt_ = !showing_alt_;
                        lucent::info("app", "view: {}", showing_alt_ ? "DIORAMA" : "reference picture");
                    }
                    break;
                case SDL_SCANCODE_P:
                    paused_ = !paused_;
                    lucent::info("app", "{}", paused_ ? "paused" : "resumed");
                    break;
                default:
                    if (showing_alt_ && controls_ && controls_->process_event(ev)) break;
                    if (key_hook_) key_hook_(static_cast<int>(ev.key.scancode));
                    break;
                }
            } else if (showing_alt_ && controls_) {
                controls_->process_event(ev);
            }
        }

        if (!quit_reason_.empty()) {
            lucent::error("app", "ending the run at frame {}: {}", frame_, quit_reason_);
            running = false;
        }

        if (opts_.max_frames > 0 && frame_ >= opts_.max_frames) {
            lucent::info("app", "reached --frames {}, quitting", opts_.max_frames);
            running = false;
        }

        if (!paused_) {
            const ButtonMask mask = replay ? replay->at(frame_) : poll_keyboard();
            // Recorded even when replaying, so a replay can be re-saved after being trimmed.
            recorded_.record(frame_, mask);
            apply(machine, mask);
            std::string gameplay_error;
            if (gameplay_step_) {
                if (!gameplay_step_(gameplay_error)) {
                    // Enhanced mode promises never to present a partial room transition. A
                    // safety-bound failure ends this run immediately; falling through would show
                    // the exact half-transition the runtime refused to call a valid step.
                    request_quit(std::move(gameplay_error));
                    running = false;
                    continue;
                }
            } else {
                machine.run_frame();
            }
            if (on_frame) on_frame(frame_);
            ++frame_;
        }
        present(machine);

        const std::uint64_t work_ns = SDL_GetTicksNS() - work_started_ns;
        total_work_ns += work_ns;
        max_work_ns = std::max(max_work_ns, work_ns);
        ++measured_frames;
        if (static_cast<double>(work_ns) * 1e-9 > kFrameSeconds) ++missed_frames;

        // Pace to the real frame rate. With vsync on a 60 Hz display this mostly no-ops; it matters
        // on other refresh rates and when vsync is off.
        next_frame_ns += static_cast<std::uint64_t>(kFrameSeconds * 1e9);
        const std::uint64_t now = SDL_GetTicksNS();
        if (next_frame_ns > now) {
            SDL_DelayNS(next_frame_ns - now);
        } else {
            next_frame_ns = now; // fell behind; do not try to catch up in a burst
        }
    }

    lucent::info("app", "ran {} frame(s)", frame_);
    if (measured_frames > 0) {
        const double average_ms = static_cast<double>(total_work_ns) / measured_frames / 1e6;
        const double maximum_ms = static_cast<double>(max_work_ns) / 1e6;
        lucent::info("app", "frame work: average {:.2f} ms, maximum {:.2f} ms, {} of {} over {:.2f} ms", average_ms,
                     maximum_ms, missed_frames, measured_frames, kFrameSeconds * 1000.0);
    }

    std::string err;
    if (!opts_.record_path.empty()) {
        if (recorded_.save(opts_.record_path, err))
            lucent::info("app", "input log written to {} ({} changes over {} frames)", opts_.record_path.string(),
                         recorded_.entries(), frame_);
        else lucent::error("app", "input log: {}", err);
    }
    if (!opts_.battery_path.empty() && machine.has_battery()) {
        if (machine.save_battery(opts_.battery_path, err))
            lucent::info("app", "battery save written to {}", opts_.battery_path.string());
        else lucent::error("app", "battery save: {}", err);
    }
}

} // namespace ffa::app
