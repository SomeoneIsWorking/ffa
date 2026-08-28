// Interactive host window for the standalone native world slice.
#pragma once

#include <string>

#include "app/native_game_session.h"
#include "app/native_player_presentation.h"
#include "game/native_simulation.h"
#include "render/camera_rig.h"
#include "render/diorama.h"
#include "world/aom_world_geometry.h"

struct SDL_Renderer;
struct SDL_Texture;
struct SDL_Window;

namespace ffa::app {

struct NativeWorldWindowOptions {
    int width      = 1024;
    int height     = 576;
    int radius     = 1;
    int max_frames = 0;
    bool vsync     = true;
    game::NativeActions scripted_actions;
    int scripted_ticks = 0;
};

class NativeWorldWindow {
  public:
    NativeWorldWindow() = default;
    ~NativeWorldWindow();

    bool open(const NativeWorldWindowOptions& options, std::string& error);
    bool run(const world::AomWorldGeometry& world, NativeGameSession& session,
             NativePlayerPresentation& player_presentation, std::string& error);

  private:
    bool update_scene(const world::AomWorldGeometry& world, const NativeSessionSnapshot& snapshot,
                      NativePlayerPresentation& player_presentation, std::string& error);
    bool present(std::string& error);

    NativeWorldWindowOptions options_;
    SDL_Window* window_     = nullptr;
    SDL_Renderer* renderer_ = nullptr;
    SDL_Texture* texture_   = nullptr;
    render::Diorama diorama_;
    render::CameraRig camera_rig_;
    int streamed_room_x_ = -1;
    int streamed_room_y_ = -1;
};

} // namespace ffa::app
