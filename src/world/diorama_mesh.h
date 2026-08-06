// Turns a room into 3D geometry for the diorama.
//
// A room is 10x8 metatiles, each 16x16 px, and the diorama places one unit cube per metatile so the
// world is 10x8 units with height in the same unit. Height comes from PASSABILITY for now — a cell
// a land object cannot enter is a raised block — which is honest but crude: it makes a tree, a wall
// and a cliff the same shape. Hand-authored per-metatile heights are the planned replacement
// (docs/re-frontier.md, step `metatile-heights`); until they exist the renderer must not pretend
// otherwise, so the source of every height is recorded per cell.
#pragma once

#include <cstdint>
#include <span>
#include <vector>

#include "world/rom_data.h"

namespace ffa::world {

inline constexpr int kRoomW = 10;
inline constexpr int kRoomH = 8;

struct Vertex {
    float x, y, z;
    float nx, ny, nz;
    float r, g, b;
};

enum class HeightSource : std::uint8_t {
    kFloor,        // land-passable: flat
    kWaterSurface, // water-passable but not land: slightly recessed
    kBlockedGuess, // not passable: raised. A GUESS at shape, not authored data.
};

struct CellInfo {
    std::uint8_t metatile = 0;
    float height = 0.0f;
    HeightSource source = HeightSource::kFloor;
};

struct RoomMesh {
    std::vector<Vertex> vertices;
    std::array<CellInfo, kRoomW * kRoomH> cells{};

    // How many cells got their height from a guess rather than authored data. Printed by the
    // renderer so a diorama built almost entirely of guesses cannot look like a finished one.
    int guessed_cells() const {
        int n = 0;
        for (const auto& c : cells) {
            if (c.source == HeightSource::kBlockedGuess) ++n;
        }
        return n;
    }
};

// `palette_rgb` is 8 palettes x 4 colours of linear RGB; `cell_palette` is the BG palette index per
// cell, both as harvested from the running machine. Pass empty spans to fall back to grey, which is
// rendered obviously flat rather than invented.
RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles,
                         std::span<const float> palette_rgb,
                         std::span<const std::uint8_t> cell_palette);

// ── characters ──────────────────────────────────────────────────────────────────────────────────
// Sprites are billboards: upright quads that face the camera, standing on the floor at the entity's
// position. That is the HD-2D convention and it is also the honest one here — the game's characters
// ARE 2D, and the pixels come from live OAM+VRAM rather than anything invented.

struct SpriteVertex {
    float x, y, z;     // world position of the quad corner
    float u, v;        // into the sprite atlas
    float ox, oy;      // billboard offset in camera space, applied in the vertex shader
};

struct SpriteBatch {
    std::vector<SpriteVertex> vertices;
    int quads = 0;
    int oam_entries_seen = 0;   // how many were visible; quads may differ if any were rejected
};

// `oam` is the guest's 160 bytes. `tall` selects 8x16 sprite mode (FFA uses it). Sprites parked
// offscreen are skipped, and the count of those actually seen is reported so an empty batch is
// distinguishable from a batch that was never given anything.
SpriteBatch build_sprite_batch(std::span<const std::uint8_t> oam, bool tall);


}  // namespace ffa::world
