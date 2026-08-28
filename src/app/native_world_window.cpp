#include "app/native_world_window.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <cstdint>
#include <format>
#include <optional>
#include <span>

#include "app/player_input.h"
#include "game/timing.h"
#include "lucent/log.h"
#include "world/aom_world_render_mesh.h"

namespace ffa::app {
namespace {

float facing_yaw(game::NativeFacing facing) {
    switch (facing) {
    case game::NativeFacing::kNorth: return 0.0f;
    case game::NativeFacing::kSouth: return 180.0f;
    case game::NativeFacing::kEast: return -90.0f;
    case game::NativeFacing::kWest: return 90.0f;
    }
    return 0.0f;
}

game::NativeActions native_actions(const PlayerInput& input) {
    return {.right = input.right, .left = input.left, .up = input.up, .down = input.down};
}

} // namespace

NativeWorldWindow::~NativeWorldWindow() {
    if (texture_) SDL_DestroyTexture(texture_);
    if (renderer_) SDL_DestroyRenderer(renderer_);
    if (window_) SDL_DestroyWindow(window_);
}

bool NativeWorldWindow::open(const NativeWorldWindowOptions& options, std::string& error) {
    options_ = options;
    if ((!SDL_WasInit(SDL_INIT_VIDEO) && !SDL_InitSubSystem(SDL_INIT_VIDEO)) ||
        (!SDL_WasInit(SDL_INIT_GAMEPAD) && !SDL_InitSubSystem(SDL_INIT_GAMEPAD))) {
        error = std::format("SDL subsystems failed to start: {}", SDL_GetError());
        return false;
    }
    if (!SDL_CreateWindowAndRenderer("FFA native world", options.width, options.height, SDL_WINDOW_RESIZABLE, &window_,
                                     &renderer_)) {
        error = std::format("SDL_CreateWindowAndRenderer failed: {}", SDL_GetError());
        return false;
    }
    SDL_SetRenderVSync(renderer_, options.vsync ? 1 : 0);
    texture_ = SDL_CreateTexture(renderer_, SDL_PIXELFORMAT_RGBA32, SDL_TEXTUREACCESS_STREAMING, options.width,
                                 options.height);
    if (!texture_) {
        error = std::format("SDL_CreateTexture failed: {}", SDL_GetError());
        return false;
    }
    SDL_SetTextureScaleMode(texture_, SDL_SCALEMODE_LINEAR);
    SDL_SetRenderLogicalPresentation(renderer_, options.width, options.height, SDL_LOGICAL_PRESENTATION_LETTERBOX);
    if (!diorama_.init(nullptr, options.width, options.height, error)) return false;
    return true;
}

bool NativeWorldWindow::update_scene(const world::AomWorldGeometry& world, const NativeSessionSnapshot& snapshot,
                                     NativePlayerPresentation& player_presentation, std::string& error) {
    if (snapshot.room_x != streamed_room_x_ || snapshot.room_y != streamed_room_y_) {
        const world::AomSurfacePalette palette{
            .floor = {0.47f, 0.49f, 0.39f},
            .wall  = {0.20f, 0.22f, 0.20f},
        };
        const world::AomWorldRenderMesh mesh =
            world::build_aom_world_render_mesh(world, snapshot.room_x, snapshot.room_y, options_.radius, palette);
        diorama_.set_models(mesh.mesh);
        streamed_room_x_ = snapshot.room_x;
        streamed_room_y_ = snapshot.room_y;
        lucent::info("render", "native stream: room ({}, {}), {} room(s), {} exact triangles", snapshot.room_x,
                     snapshot.room_y, mesh.rooms, mesh.source_triangles);
    }

    std::optional<world::SpriteBatch> player = player_presentation.build(snapshot.player, error);
    if (!player) return false;
    if (camera_rig_.mode() == render::CameraMode::kFirst) player->vertices.clear();
    diorama_.set_sprites(*player, player_presentation.atlas(), player_presentation.revision(),
                         player_presentation.palette());

    render::RigInput rig{
        .have_player   = true,
        .player_x      = snapshot.player.position.x,
        .player_y      = snapshot.player.position.y,
        .player_z      = snapshot.player.position.z,
        .facing_known  = true,
        .facing_yaw    = facing_yaw(snapshot.player.facing),
        .room_center_x = (static_cast<float>(snapshot.room_x) + 0.5f) * world::AomWorldGeometry::kRoomWidth,
        .room_center_y = snapshot.player.position.y,
        .room_center_z = (static_cast<float>(snapshot.room_y) + 0.5f) * world::AomWorldGeometry::kRoomDepth,
        .map_key       = static_cast<int>(snapshot.map),
    };
    const render::Camera camera = camera_rig_.solve(rig, static_cast<float>(game::kDmgFrameSeconds));
    return diorama_.render(camera, error);
}

bool NativeWorldWindow::present(std::string& error) {
    const std::span<const std::uint32_t> pixels = diorama_.pixels();
    if (pixels.size() != static_cast<std::size_t>(options_.width) * options_.height) {
        error = std::format("native renderer returned {} pixels, expected {}", pixels.size(),
                            static_cast<std::size_t>(options_.width) * options_.height);
        return false;
    }
    if (!SDL_UpdateTexture(texture_, nullptr, pixels.data(), options_.width * sizeof(std::uint32_t))) {
        error = std::format("SDL_UpdateTexture failed: {}", SDL_GetError());
        return false;
    }
    if (!SDL_RenderClear(renderer_) || !SDL_RenderTexture(renderer_, texture_, nullptr, nullptr) ||
        !SDL_RenderPresent(renderer_)) {
        error = std::format("native window presentation failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool NativeWorldWindow::run(const world::AomWorldGeometry& world, NativeGameSession& session,
                            NativePlayerPresentation& player_presentation, std::string& error) {
    lucent::info("app", "native controls: arrows/WASD move · C camera · Q/E turn · R/F tilt · -/= zoom · 0 reset");
    bool running                = true;
    int frame                   = 0;
    std::uint64_t next_frame_ns = SDL_GetTicksNS();
    while (running) {
        SDL_Event event;
        while (SDL_PollEvent(&event)) {
            if (event.type == SDL_EVENT_QUIT) running = false;
            if (event.type == SDL_EVENT_KEY_DOWN) {
                switch (event.key.scancode) {
                case SDL_SCANCODE_ESCAPE: running = false; break;
                case SDL_SCANCODE_C: camera_rig_.cycle_mode(); break;
                case SDL_SCANCODE_Q: camera_rig_.nudge(-5.0f, 0.0f, 0.0f); break;
                case SDL_SCANCODE_E: camera_rig_.nudge(5.0f, 0.0f, 0.0f); break;
                case SDL_SCANCODE_R: camera_rig_.nudge(0.0f, 3.0f, 0.0f); break;
                case SDL_SCANCODE_F: camera_rig_.nudge(0.0f, -3.0f, 0.0f); break;
                case SDL_SCANCODE_MINUS: camera_rig_.nudge(0.0f, 0.0f, 1.0f); break;
                case SDL_SCANCODE_EQUALS: camera_rig_.nudge(0.0f, 0.0f, -1.0f); break;
                case SDL_SCANCODE_0: camera_rig_.reset(); break;
                default: break;
                }
            }
        }
        if (!running) break;

        const game::NativeActions actions =
            frame < options_.scripted_ticks ? options_.scripted_actions : native_actions(poll_player_input());
        session.tick(actions);
        const std::optional<NativeSessionSnapshot> snapshot = session.snapshot();
        if (!snapshot) {
            error = "native player left the imported room grid";
            return false;
        }
        if (!update_scene(world, *snapshot, player_presentation, error) || !present(error)) return false;
        ++frame;
        if (render::Diorama::device_lost()) {
            error = render::Diorama::device_lost_reason();
            return false;
        }
        if (options_.max_frames > 0 && frame >= options_.max_frames) running = false;

        next_frame_ns += static_cast<std::uint64_t>(game::kDmgFrameSeconds * 1e9);
        const std::uint64_t now = SDL_GetTicksNS();
        if (next_frame_ns > now) SDL_DelayNS(next_frame_ns - now);
        else next_frame_ns = now;
    }
    const std::optional<NativeSessionSnapshot> final = session.snapshot();
    if (final) {
        lucent::info("app", "native session: {} frames, player ({:.4f}, {:.4f}, {:.4f}), room ({}, {})", frame,
                     final->player.position.x, final->player.position.y, final->player.position.z, final->room_x,
                     final->room_y);
    }
    return true;
}

} // namespace ffa::app
