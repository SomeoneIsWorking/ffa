// The interactive shell: a window, a controller, and the hotkeys that turn a play session into a
// reusable fixture.
//
// This draws the reference picture (SameBoy's own output) at integer scale. It is NOT the HD-2D
// renderer — that comes later and consumes the state view instead. Keeping the two separate means
// the diorama can be developed against a picture that is known to be correct.
#pragma once

#include <cstdint>
#include <functional>
#include <filesystem>
#include <string>

#include "app/input_log.h"

struct SDL_Window;
struct SDL_Renderer;
struct SDL_Texture;

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

struct WindowOptions {
    int scale = 4;
    bool vsync = true;
    std::filesystem::path state_path;    // F5 saves here, F9 loads
    std::filesystem::path battery_path;  // written on exit when the cartridge has save RAM
    std::filesystem::path record_path;   // written on exit when recording
    std::filesystem::path screenshot_dir;
    // Quit automatically after this many frames (0 = run until the user quits).
    // Used to exercise the real windowed path in an automated run.
    int max_frames = 0;
};

class Window {
 public:
    ~Window();

    bool open(const std::string& title, const WindowOptions& opts, std::string& error);

    // Called after every emulated frame. This is how a human playing can feed the same data
    // collection a headless run does — a person finds a room's exit in seconds where an automated
    // sweep can comb an interior for 60,000 frames and never leave it.
    using FrameHook = std::function<void(int frame)>;

    // Runs until the user quits. `replay`, when non-null, drives the buttons instead of the
    // keyboard, so a recorded session reproduces exactly.
    void run(gb::Machine& machine, const InputLog* replay, const FrameHook& on_frame = {});

    const InputLog& recorded() const { return recorded_; }

 private:
    void present(const gb::Machine& machine);
    ButtonMask poll_keyboard() const;
    void apply(gb::Machine& machine, ButtonMask mask);
    void take_screenshot(const gb::Machine& machine);

    SDL_Window* window_ = nullptr;
    SDL_Renderer* renderer_ = nullptr;
    SDL_Texture* texture_ = nullptr;
    WindowOptions opts_;
    InputLog recorded_;
    int frame_ = 0;
    int screenshot_index_ = 0;
    bool paused_ = false;
};

}  // namespace ffa::app
