// Turns a room into diorama geometry.
//
// A room is 10x8 metatiles, each 16x16 px, and one metatile is one world unit. Every picture the
// game draws is used UNMODIFIED, in one of two positions: lying flat on the ground, or standing up
// facing the camera. Which one, and what each standing object's footprint is, comes from the
// hand-authored placement table (world/metatile_shapes.h).
//
// Nothing is extruded and no vertical face is ever painted. A Game Boy metatile is drawn from
// above and contains no picture of the object's side, so a box could only be finished with a
// fabrication — top-down art stretched down a wall, or a palette gradient standing in for one.
// Both were tried and both are inventions. Standing the picture up instead is the HD-2D convention
// for a 2D game, and it is what the character sprites already do.
//
// A metatile with no authored entry lies FLAT, and those cells are COUNTED and named in the log:
// flat is the only fallback that invents nothing, and a room that should have things standing in
// it then looks visibly unfinished rather than quietly guessed.
#pragma once

#include <cstdint>
#include <span>
#include <vector>

#include "world/art_assets.h"
#include "world/metatile_shapes.h"
#include "world/vox_model.h"
#include "world/rom_data.h"

namespace ffa::world {

inline constexpr int kRoomW = 10;
inline constexpr int kRoomH = 8;

struct Vertex {
    float x, y, z;
    float nx, ny, nz;
    float u, v;        // into the BG tile atlas (colour INDICES, not colours)
    float palette;     // which of the 8 BG palettes this tile uses
    float shade;       // darkening: ambient occlusion on the ground beside a standing object, and
                       // a flat step on standing pictures so they do not wash into the floor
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

// What the ROM says about a cell. It never decides the drawing — it is two bits and cannot tell a
// tree from a cliff — but the tuning report prints it, because it is the strongest hint available
// about what a metatile is before a human looks at the picture.
enum class RomClass : std::uint8_t {
    kWalkable,
    kWater,
    kBlocksLandOnly,     // a flying object passes over: furniture, rocks, bushes
    kBlocksLandAndAir,   // walls, trees, cliffs
    kUndefined,          // the map's metatile table does not define this index
};

struct CellInfo {
    std::uint8_t metatile = 0;
    ShapeSpec spec{};
    int object = -1;       // which merged object this cell belongs to; ungrouped cells get their own
    bool authored = false;
    RomClass rom_class = RomClass::kWalkable;
};

// A quad of hand-designed artwork: plain world-space corners and atlas UVs. It carries no palette,
// because the artwork is already in colour — that is the whole point of it existing.
struct ArtVertex {
    float x, y, z;
    float u, v;
    float shade;   // the same ambient-occlusion darkening the ground gets, so it sits in the room
};

// A face of a hand-woven voxel model. It carries its COLOUR rather than a texture coordinate: the
// model's palette came with the file, so there is nothing to look up and no atlas to pack. That is
// also why these are a stream of their own instead of joining the art pass — a model needs no
// texture at all, and giving it one would mean inventing a place to put 256 colours.
struct ModelVertex {
    float x, y, z;
    float nx, ny, nz;
    float r, g, b;
    float shade;
};

struct RoomMesh {
    std::vector<Vertex> vertices;
    std::vector<ArtVertex> art_vertices;   // objects drawn from hand-designed artwork instead
    std::vector<ModelVertex> model_vertices;   // hand-woven .vox objects
    std::array<CellInfo, kRoomW * kRoomH> cells{};

    // How finished this room is, reported with its denominator every time. An unauthored cell lies
    // flat, so a room full of them looks like a floor plan rather than a diorama — which is the
    // honest appearance for a room nobody has placed yet.
    int authored_cells = 0;
    int unauthored_cells = 0;
    int standing_objects = 0;

    // How many standing objects asked for hand-designed replacement art by name, and how many
    // actually got it. The two being different means artwork was requested and not found, and
    // those objects fell back to the game's own tiles — which looks like badly drawn art rather
    // than missing art unless it is said out loud.
    int authored_art_requests = 0;
    int authored_art_drawn = 0;
    // Ground cells drawn from hand-designed artwork rather than the game's tiles. Counted
    // separately because the floor is the biggest surface in the room: a room whose walls are drawn
    // and whose floor is not looks worse than one where neither is.
    int ground_art_cells = 0;
    // Cells built from voxel columns of the game's own pixels, and how many columns that took.
    int voxel_cells = 0;
    int voxel_columns = 0;
    // Hand-woven models: how many cells asked for one, how many got one, and how many faces they
    // came to. Requested and drawn differing means a model was named and not found, and those
    // objects fell back to the game's pixels — which looks like a badly woven model rather than a
    // missing one unless it is said.
    int model_requests = 0;
    int model_drawn = 0;
    int model_faces = 0;
};

// Each 16x16 metatile becomes four textured 8x8 quads so the game's own artwork lands on the
// geometry — that is what makes this a diorama rather than coloured boxes.
//
// `shapes` + `map` decide the FORM of each cell; `metatiles` is the fallback for anything not yet
// authored; `art` decides what is drawn, one entry per cell, read from the live BG tilemap. Passing
// fewer art entries than cells is not papered over: the mesh is built untextured and the renderer
// says so, because a diorama textured from stale or absent data is indistinguishable from a working
// one. A null `shapes` means nothing is authored and every cell is derived — which is reported, not
// silently accepted.
// `ambient_occlusion` bakes corner darkening into the vertices; 0 leaves every surface uniformly
// lit, which is the raw geometry with no effect on top of it.
// `tile_pixels` is the BG tile atlas as colour INDICES, the same buffer the renderer uploads. The
// voxel placement needs it on the CPU: it decides which PIXELS of a tile stand up, and it points
// every face of a raised column at that pixel's own texel so the sides are the game's own colours.
// Without it a voxel cell cannot be built and says so rather than drawing a flat square.
RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles, std::span<const CellArt> art,
                         const ShapeTable* shapes, int map, const ArtAtlas* assets = nullptr,
                         std::span<const std::uint8_t> tile_pixels = {},
                         float ambient_occlusion = 0.34f, const VoxLibrary* models = nullptr,
                         std::span<const float> bg_palette_rgb = {});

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

// Which of the characters is the player, and what to do about it. The camera follows the player's
// OWN BILLBOARD rather than converting the entity's coordinates a second time: the billboard anchor
// is what the character is actually drawn at, and a camera derived from a parallel conversion can
// disagree with it by a few pixels every frame in a way that looks like jitter and is really two
// answers to one question.
struct PlayerLocate {
    int screen_x = 0;   // the player entity's WRAM position: OAM biased back by (-8, -16)
    int screen_y = 0;
    bool hide = false;  // first person: you do not see your own body plastered across the lens
};

struct SpriteBatch {
    std::vector<SpriteVertex> vertices;   // contact shadows first, then the characters
    int shadow_vertices = 0;
    int quads = 0;
    // Where the player's character was found, in world units, when a PlayerLocate was given.
    // `player_found` false means no character matched — reported, never substituted.
    bool player_found = false;
    float player_x = 0.0f, player_z = 0.0f;
    int player_match_px = -1;   // how far the match was, in screen pixels; the evidence for it
    int oam_entries_seen = 0;   // how many were visible; quads may differ if any were rejected
    // How many CHARACTERS those entries were grouped into. A character is drawn from several
    // hardware sprites, and each one is a quad — but they share one world anchor so the picture
    // turns as a whole. Reported next to the entry count, because the two being equal means the
    // grouping found nothing and every sprite is standing on its own again.
    int characters = 0;
    // Groups too wide to be one character, i.e. where the touching heuristic probably merged two.
    int suspect_groups = 0;
};

// `oam` is the guest's 160 bytes. `tall` selects 8x16 sprite mode (FFA uses it). Sprites parked
// offscreen are skipped, and the count of those actually seen is reported so an empty batch is
// distinguishable from a batch that was never given anything.
// `player` is optional: with it, the character group nearest the player's entity position is
// identified (and hidden if asked), which is what the follow and first-person cameras anchor to.
SpriteBatch build_sprite_batch(std::span<const std::uint8_t> oam, bool tall,
                               bool contact_shadows = true, const PlayerLocate* player = nullptr);


}  // namespace ffa::world
