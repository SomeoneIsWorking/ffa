// Turns a room into 3D geometry for the diorama.
//
// A room is 10x8 metatiles, each 16x16 px, and the diorama places one box per metatile so the world
// is 10x8 units with height in the same unit. Height comes from the ROM's own passability flags:
// walkable is flat, water is recessed, and a blocked cell is LOW or TALL depending on whether a
// flying object may pass over it — the game's own distinction between furniture and a wall.
//
// That is two levels, not a shape. Within a level a tree and a cliff are still the same box, so
// per-metatile heights remain the planned refinement (docs/re-frontier.md, step
// `metatile-heights`) and the source of every height is recorded per cell.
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
    float u, v;        // into the BG tile atlas (colour INDICES, not colours)
    float palette;     // which of the 8 BG palettes this tile uses
    float shade;       // face darkening: 1 on top faces, less on sides; also carries ambient
                       // occlusion on floor vertices that touch a raised cell
    // Negative on a top face, which is TEXTURED. On a side face it is the height fraction, 1 at
    // the top edge and 0 at the base, and the face is drawn as a flat gradient between the cell
    // palette's two darkest colours instead.
    //
    // Sides are not textured because a Game Boy metatile is drawn from ABOVE: it has no vertical
    // face to sample. Painting its top-down artwork onto a wall produced meaningless diagonal
    // streaks across the whole bottom of the frame. The gradient keeps each material's own hue —
    // purple rock stays purple, grey stone stays grey — without inventing artwork that does not
    // exist in the ROM.
    float side;
};

// What the game is actually drawing in a cell's four 8x8 quadrants.
//
// This does NOT come from the ROM metatile table. The tile indices there address a per-map
// graphics set, and the game copies only the tiles a room needs into VRAM through a first-use
// allocator — so ROM tile $1b is VRAM slot $93 in one room and something else in the next. Reading
// the ROM index as a VRAM slot put the HUD font on the terrain. The BG tilemap is where the
// resolved answer lives, together with the CGB attribute byte that carries palette, VRAM bank and
// flips, so the art is taken from there.
struct CellArt {
    struct Sub {
        std::uint16_t tile = 0;      // atlas slot: BG tile index + 256 per VRAM bank
        std::uint8_t palette = 0;    // BG palette 0-7
        bool flip_x = false;
        bool flip_y = false;
    };
    std::array<Sub, 4> sub{};        // top-left, top-right, bottom-left, bottom-right
};

enum class HeightSource : std::uint8_t {
    kFloor,        // land-passable: flat
    kWaterSurface, // water-passable but not land: slightly recessed
    kLowObstacle,  // blocks land but not air: furniture, rocks, bushes. From the ROM's air mask.
    kTallBlock,    // blocks land AND air: walls, trees, cliffs. From the ROM's air mask.
};

struct CellInfo {
    std::uint8_t metatile = 0;
    float height = 0.0f;
    HeightSource source = HeightSource::kFloor;
};

struct RoomMesh {
    std::vector<Vertex> vertices;
    std::array<CellInfo, kRoomW * kRoomH> cells{};

    // Cells whose height came from the ROM's passability flags rather than a per-metatile shape.
    // Printed by the renderer, because two levels is still not a shape: within each level a tree
    // and a cliff, or a table and a pot, are the same box.
    int classed_cells() const {
        int n = 0;
        for (const auto& c : cells) {
            if (c.source == HeightSource::kLowObstacle || c.source == HeightSource::kTallBlock) ++n;
        }
        return n;
    }
};

// Each 16x16 metatile becomes four textured 8x8 quads so the game's own artwork lands on the
// geometry — that is what makes this a diorama rather than coloured boxes.
//
// `room_tiles` and `metatiles` decide SHAPE (which cells are raised); `art` decides what is drawn,
// one entry per cell, read from the live BG tilemap. Passing fewer art entries than cells is not
// papered over: the mesh is built flat and untextured and the renderer says so, because a diorama
// textured from stale or absent data is indistinguishable from a working one.
RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles,
                         std::span<const CellArt> art);

// ── characters ──────────────────────────────────────────────────────────────────────────────────
// Sprites are billboards: upright quads that face the camera, standing on the floor at the entity's
// position. That is the HD-2D convention and it is also the honest one here — the game's characters
// ARE 2D, and the pixels come from live OAM+VRAM rather than anything invented.

struct SpriteVertex {
    float x, y, z;     // world position of the quad corner
    float u, v;        // into the sprite atlas (colour INDICES, not colours)
    float ox, oy;      // billboard offset in camera space, applied in the vertex shader
    float palette;     // which of the 8 OBJ palettes this sprite uses
};

struct SpriteBatch {
    std::vector<SpriteVertex> vertices;   // contact shadows first, then the characters
    int shadow_vertices = 0;
    int quads = 0;
    int oam_entries_seen = 0;   // how many were visible; quads may differ if any were rejected
};

// `oam` is the guest's 160 bytes. `tall` selects 8x16 sprite mode (FFA uses it). Sprites parked
// offscreen are skipped, and the count of those actually seen is reported so an empty batch is
// distinguishable from a batch that was never given anything.
SpriteBatch build_sprite_batch(std::span<const std::uint8_t> oam, bool tall);


}  // namespace ffa::world
