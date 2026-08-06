// The HD-2D diorama renderer.
//
// Draws a room as real 3D geometry through SDL_GPU. Deliberately offscreen-capable: it renders to a
// texture and can hand back the pixels, so a diorama frame can be checked in a headless run the
// same way every other part of this port is checked, instead of only being looked at.
#pragma once

#include <cstdint>
#include <span>
#include <string>
#include <vector>

#include "world/diorama_mesh.h"

struct SDL_GPUDevice;
struct SDL_GPUGraphicsPipeline;
struct SDL_GPUBuffer;
struct SDL_GPUTexture;
struct SDL_GPUSampler;
struct SDL_Window;

namespace ffa::render {

// The tile atlases hold BOTH VRAM banks — 256 tiles each, bank 1 stacked under bank 0 — because on a
// CGB the tilemap's attribute byte picks the bank per tile, and reading only bank 0 draws the wrong
// artwork wherever the game used bank 1. 16 tiles across, 32 down: 256 slots per bank.
inline constexpr int kBgAtlasW = 128;
inline constexpr int kBgAtlasH = 256;

struct Camera {
    // An HD-2D camera: high, tilted down, looking at the middle of the room. Not a top-down view —
    // the tilt is what makes extruded geometry read as a diorama.
    float pitch_degrees = 52.0f;
    // Framed so a whole 10x8 room fits with margin: at this pitch the room is foreshortened, so the
    // distance is set from the room's diagonal rather than its width.
    float distance = 15.4f;
    float fov_degrees = 40.0f;
    float target_x = world::kRoomW * 0.5f;
    float target_z = world::kRoomH * 0.5f;
};

class Diorama {
 public:
    ~Diorama();

    // `window` may be null for a headless render. Returns false with `error` filled.
    bool init(SDL_Window* window, int width, int height, std::string& error);

    // `index_atlas` is a 128x256 R8 image of the guest's BG tiles storing a colour INDEX 0-3 per
    // pixel; `palette_rgb` is 32 RGB triples (8 palettes x 4), GBC-corrected.
    void set_mesh(const world::RoomMesh& mesh, std::span<const std::uint8_t> index_atlas,
                  std::span<const float> palette_rgb);

    // Characters. `index_atlas` is a 128x256 R8 image of the guest's OBJ tiles across both VRAM
    // banks, storing a colour INDEX 0-3 per pixel; `obj_palette_rgb` is 32 GBC-corrected RGB
    // triples (8 OBJ palettes x 4). Index 0 is transparent, as on the hardware.
    void set_sprites(const world::SpriteBatch& batch, std::span<const std::uint8_t> index_atlas,
                     std::span<const float> obj_palette_rgb);

    // Renders one frame. With a window, presents to it; otherwise renders offscreen.
    bool render(const Camera& camera, std::string& error);

    // The last rendered frame as RGBA8888, for headless verification. Empty if nothing was drawn.
    std::span<const std::uint32_t> pixels() const { return readback_; }

    int width() const { return width_; }
    int height() const { return height_; }

 private:
    bool create_pipeline(std::string& error);
    bool create_sprite_pipeline(std::string& error);
    bool read_back(std::string& error);

    SDL_GPUDevice* device_ = nullptr;
    SDL_Window* window_ = nullptr;
    SDL_GPUGraphicsPipeline* pipeline_ = nullptr;
    SDL_GPUBuffer* vertex_buffer_ = nullptr;
    SDL_GPUGraphicsPipeline* sprite_pipeline_ = nullptr;
    SDL_GPUBuffer* sprite_buffer_ = nullptr;
    SDL_GPUTexture* sprite_atlas_ = nullptr;
    SDL_GPUTexture* tile_atlas_ = nullptr;
    float palette_[32 * 4]{};
    float obj_palette_[32 * 4]{};
    SDL_GPUSampler* sampler_ = nullptr;
    std::uint32_t sprite_vertex_count_ = 0;
    SDL_GPUTexture* colour_target_ = nullptr;
    SDL_GPUTexture* depth_target_ = nullptr;
    int width_ = 0, height_ = 0;
    std::uint32_t vertex_count_ = 0;
    std::vector<std::uint32_t> readback_;
};

}  // namespace ffa::render
