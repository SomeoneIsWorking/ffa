#pragma once

#include <filesystem>
#include <memory>
#include <string>

#include "app/control_state.h"

union SDL_Event;
struct SDL_Renderer;
struct SDL_Window;

namespace ffa::app {

class ControlPanel {
  public:
    ControlPanel();
    ~ControlPanel();
    ControlPanel(const ControlPanel&)            = delete;
    ControlPanel& operator=(const ControlPanel&) = delete;

    bool open(SDL_Window* window, SDL_Renderer* renderer, const std::filesystem::path& data_dir, ControlState& state,
              std::string& error);
    bool process_event(SDL_Event& event);
    void render(int width, int height);
    void toggle();
    bool visible() const;

  private:
    class Impl;
    std::unique_ptr<Impl> impl_;
};

} // namespace ffa::app
