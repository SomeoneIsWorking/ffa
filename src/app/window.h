// The interactive shell: a window, a controller, and the hotkeys that turn a play session into a
// reusable fixture.
//
// This draws the reference picture (SameBoy's own output) at integer scale. It is NOT the HD-2D
// renderer — that comes later and consumes the state view instead. Keeping the two separate means
// the diorama can be developed against a picture that is known to be correct.
#pragma once

#include <cstdint>
#include <filesystem>
#include <functional>
#include <memory>
#include <span>
#include <string>

#include "app/input_log.h"

struct SDL_Window;
struct SDL_Renderer;
struct SDL_Texture;

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

class ControlPanel;
struct ControlState;

struct WindowOptions {
    // Vertical Game Boy scale. The shipping window is 16:9; scale 4 means 1024x576 rather than
    // stretching the 160x144 reference picture. The reference remains integer-scaled inside it.
    int scale  = 4;
    bool vsync = true;
    std::filesystem::path state_path;   // F5 saves here, F9 loads
    std::filesystem::path battery_path; // written on exit when the cartridge has save RAM
    std::filesystem::path record_path;  // written on exit when recording
    std::filesystem::path screenshot_dir;
    bool start_in_diorama = false;
    // Quit automatically after this many frames (0 = run until the user quits).
    // Used to exercise the real windowed path in an automated run.
    int max_frames = 0;
};

struct WindowExtent {
    int width  = 0;
    int height = 0;
};

// Pure sizing policy used by Window::open and tests. A 16:9 default is part of the shipping target,
// not a flag that only insiders know; the original Game Boy picture is letterboxed inside it.
WindowExtent default_window_extent(int vertical_scale);

class Window {
  public:
    Window();
    ~Window();

    bool open(const std::string& title, const WindowOptions& opts, std::string& error);

    // Physical pixels the window will actually present. The diorama's offscreen target must match
    // this instead of rendering a fixed oversized image and synchronously reading back pixels the
    // window immediately discards while scaling down.
    bool output_size(int& width, int& height) const;

    // Called after every emulated frame. This is how a human playing can feed the same data
    // collection a headless run does — a person finds a room's exit in seconds where an automated
    // sweep can comb an interior for 60,000 frames and never leave it.
    using FrameHook = std::function<void(int frame)>;

    // Owns one presented simulation step. Vanilla leaves this unset and runs exactly one guest
    // frame; enhanced mode installs its cadence here so input recording, presentation and room
    // traversal still share one outer frame counter.
    using GameplayStepHook = std::function<bool(std::string& error)>;
    void set_gameplay_step(GameplayStepHook hook) { gameplay_step_ = std::move(hook); }

    // Supplies an alternate picture to show instead of the reference one — the diorama. Returns
    // the pixels and sets their dimensions; an empty span means "nothing to show this frame", and
    // the window falls back to the reference picture rather than presenting a blank.
    using ViewHook = std::function<std::span<const std::uint32_t>(int& w, int& h)>;
    void set_alt_view(ViewHook hook) { alt_view_ = std::move(hook); }

    // A key press the window itself does not handle, offered to the owner. The int is an
    // SDL_Scancode, kept as an int so this header does not drag SDL in.
    //
    // Anything bound here must NOT be a game button: TAB was once both "switch view" and Select,
    // so every view change also pressed Select in the game. The window's own hotkeys are tried
    // first, so this cannot shadow them either.
    using KeyHook = std::function<void(int scancode)>;
    void set_key_hook(KeyHook hook) { key_hook_ = std::move(hook); }

    // Called only after F9 successfully replaces the whole guest state and any installed native
    // checkpoint. Derived geometry/camera caches must invalidate at that boundary; retained actor,
    // atlas, and palette histories have already been restored by the state-load hook.
    using StateLoadedHook = std::function<void()>;
    void set_state_loaded_hook(StateLoadedHook hook) { state_loaded_hook_ = std::move(hook); }

    // Enhanced rendering has native presentation history that must be saved and loaded with the
    // guest state. Window still owns the F5/F9 hotkeys; an installed coordinator owns persistence.
    // Leaving these unset preserves the direct SameBoy-state path for the vanilla renderer.
    using StateSaveHook = std::function<bool(const std::filesystem::path&, std::string& error)>;
    using StateLoadHook = std::function<bool(const std::filesystem::path&, std::string& error)>;
    void set_state_hooks(StateSaveHook save, StateLoadHook load) {
        state_save_hook_ = std::move(save);
        state_load_hook_ = std::move(load);
    }

    // Adds the RmlUi presentation panel to the diorama view. The caller owns `state` for the whole
    // run; the UI and renderer deliberately share it rather than synchronising two copies.
    bool enable_controls(ControlState& state, const std::filesystem::path& data_dir, std::string& error);

    // Runs until the user quits. `replay`, when non-null, drives the buttons instead of the
    // keyboard, so a recorded session reproduces exactly.
    void run(gb::Machine& machine, const InputLog* replay, const FrameHook& on_frame = {});

    const InputLog& recorded() const { return recorded_; }

    // Ends the run at the top of the next iteration. The reason it exists: a GPU device loss must
    // stop the frame loop, not merely blank the diorama — a view hook that returns "nothing to
    // show" is indistinguishable from a hitch, so the loop comes round and submits again into a
    // card the kernel is resetting. Callers latch, then say so here.
    void request_quit(std::string reason);

  private:
    void present(const gb::Machine& machine);
    ButtonMask poll_keyboard() const;
    void apply(gb::Machine& machine, ButtonMask mask);
    void take_screenshot(const gb::Machine& machine);
    // Reads back the presented frame (diorama + RmlUi overlays) for the automated-run evidence.
    void capture_window(int width, int height);

    SDL_Window* window_     = nullptr;
    SDL_Renderer* renderer_ = nullptr;
    SDL_Texture* texture_   = nullptr;
    WindowOptions opts_;
    InputLog recorded_;
    int frame_            = 0;
    int screenshot_index_ = 0;
    bool paused_          = false;
    ViewHook alt_view_;
    KeyHook key_hook_;
    StateLoadedHook state_loaded_hook_;
    StateSaveHook state_save_hook_;
    StateLoadHook state_load_hook_;
    GameplayStepHook gameplay_step_;
    bool showing_alt_ = false;
    std::string quit_reason_; // non-empty once request_quit has been called
    SDL_Texture* alt_texture_ = nullptr;
    int alt_w_ = 0, alt_h_ = 0;
    std::unique_ptr<ControlPanel> controls_;
};

} // namespace ffa::app
