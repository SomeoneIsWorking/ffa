// Turns a room into diorama geometry.
//
// A room is 10x8 metatiles, each 16x16 px, and one metatile is one world unit. Its exact manual
// scene (world/room_scenes.h) may leave the game's picture flat, stand it up unchanged, or place a
// named hand-authored voxel model from its own file.
//
// Nothing derives volume from the room pixels, collision bits, or object classification. Every
// volumetric cell comes from a .vox asset. A model may explicitly ask the game's art to colour its
// already-authored surfaces; the pixels never create, raise, or remove geometry.
//
// A metatile with no authored entry lies FLAT, and those cells are COUNTED and named in the log:
// flat is the only fallback that invents nothing, and a room that should have authored models then
// looks visibly unfinished rather than quietly guessed.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <vector>

#include "world/metatile_shapes.h"
#include "world/rom_data.h"
#include "world/room_scenes.h"
#include "world/vox_model.h"

namespace ffa::world {

inline constexpr int kBgAtlasCols    = 16;
inline constexpr int kBgAtlasRows    = 32;
inline constexpr float kBgHalfTexelU = 0.5f / (kBgAtlasCols * 8);
inline constexpr float kBgHalfTexelV = 0.5f / (kBgAtlasRows * 8);

struct Vertex {
    float x, y, z;
    float nx, ny, nz;
    float u, v;    // into the BG tile atlas (colour INDICES, not colours)
    float palette; // which of the 8 BG palettes this tile uses
    float shade;   // darkening: ambient occlusion on the ground beside a standing object, and
                   // a flat step on standing pictures so they do not wash into the floor
    // A `face=camera` standing picture retains this signed horizontal distance from its centre.
    // The terrain vertex shader turns that offset toward the current camera every frame; all other
    // geometry leaves both values zero and stays ordinary world-space geometry.
    float billboard_offset  = 0.0f;
    float billboard_enabled = 0.0f;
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
        std::uint16_t tile   = 0; // atlas slot: BG tile index + 256 per VRAM bank
        std::uint8_t palette = 0; // BG palette 0-7
        bool flip_x          = false;
        bool flip_y          = false;
    };
    std::array<Sub, 4> sub{}; // top-left, top-right, bottom-left, bottom-right
};

// What the ROM says about a cell. It never decides the drawing — it is two bits and cannot tell a
// tree from a cliff — but the tuning report prints it, because it is the strongest hint available
// about what a metatile is before a human looks at the picture.
enum class RomClass : std::uint8_t {
    kWalkable,
    kWater,
    kBlocksLandOnly,   // a flying object passes over: furniture, rocks, bushes
    kBlocksLandAndAir, // walls, trees, cliffs
    kUndefined,        // the map's metatile table does not define this index
};

struct CellInfo {
    std::uint8_t metatile = 0;
    ShapeSpec spec{};
    int object         = -1; // which merged object this cell belongs to; ungrouped cells get their own
    bool authored      = false;
    RomClass rom_class = RomClass::kWalkable;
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
    std::vector<ModelVertex> model_vertices; // hand-woven .vox objects
    std::array<CellInfo, kRoomW * kRoomH> cells{};

    // One height per original screen pixel for opt-in model walk surfaces. The model columns that
    // render the stairs fill this grid, so sprite feet use their real visible elevation.
    static constexpr int kSurfaceW = kRoomW * kVoxelsPerCell;
    static constexpr int kSurfaceH = kRoomH * kVoxelsPerCell;
    std::array<float, kSurfaceW * kSurfaceH> walk_surface{};

    float walk_height_at(float x, float z) const;

    // How finished this room is, reported with its denominator every time. An unauthored cell lies
    // flat, so a room full of them looks like a floor plan rather than a diorama — which is the
    // honest appearance for a room nobody has placed yet.
    int authored_cells   = 0;
    int unauthored_cells = 0;
    int standing_objects = 0;

    // Hand-woven models: how many cells asked for one, how many got one, and how many faces they
    // came to. Requested and drawn differing means a model was named and not found, and those
    // objects fell back to the game's pixels — which looks like a badly woven model rather than a
    // missing one unless it is said.
    int model_requests = 0;
    int model_drawn    = 0;
    int model_faces    = 0;
};

// Each 16x16 metatile becomes four textured 8x8 quads so the game's own artwork lands on the
// geometry — that is what makes this a diorama rather than coloured boxes.
//
// `room_scene` decides the shipping FORM of each exact cell. `shapes` remains only as a test seam
// for the shared placement grammar; a non-null room scene is authoritative and never falls through
// to it. `art` decides what is drawn, one entry per cell, read from the live BG tilemap. Passing
// fewer art entries than cells is not papered over: the mesh is built untextured and the renderer
// says so, because a diorama textured from stale or absent data is indistinguishable from a working
// one. A null `shapes` means nothing is authored and every cell is derived — which is reported, not
// silently accepted.
// `ambient_occlusion` bakes corner darkening into the vertices; 0 leaves every surface uniformly
// lit, which is the raw geometry with no effect on top of it.
// `tile_pixels` is the BG tile atlas as colour INDICES, the same buffer the renderer uploads.
// Hand-authored models using `paint=tile` need it on the CPU so each model column can sample the
// original pixel directly above it. Geometry still comes exclusively from the model's `.vox` file.
RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles, std::span<const Metatile> metatiles,
                         std::span<const CellArt> art, const ShapeTable* shapes, int map,
                         std::span<const std::uint8_t> tile_pixels = {}, float ambient_occlusion = 0.34f,
                         const VoxLibrary* models = nullptr, std::span<const float> bg_palette_rgb = {},
                         const RoomScene* room_scene = nullptr);

// ── characters ──────────────────────────────────────────────────────────────────────────────────
// Sprites are billboards: screen-upright quads that face the camera, with their feet anchored on the
// floor at the entity's position. That is the HD-2D convention and it is also the honest one here —
// the game's characters ARE 2D. Actor ownership, pose, and tile selection come from native semantic
// state; the shared tile atlas supplies the original 2bpp pixels.

struct SpriteVertex {
    float x, y, z; // world position of the quad corner
    float u, v;    // into the sprite atlas (colour INDICES, not colours)
    float ox, oy;  // offset along camera-right/camera-up, applied in the vertex shader
    float palette; // which of the 8 OBJ palettes this sprite uses
};

// One native actor resolved from the ROM's metasprite tables. `screen_x/screen_y` are the object's
// WRAM coordinates, and the two tiles are the 8x16 pieces selected by setMetaspriteForObject. The
// renderer never groups hardware sprites: one semantic object enters and one billboard comes out.
struct ActorSprite {
    int slot                = 0;
    int screen_x            = 0;
    int screen_y            = 0;
    std::uint8_t tile_left  = 0;
    std::uint8_t tile_right = 0;
    std::uint8_t attr       = 0;
    bool player             = false;
    bool hide               = false;
};

// OAM ownership input retained only by the diagnostic oracle below. It is deliberately not a
// shipping renderer input.
struct CharacterLocate {
    int screen_x = 0; // the player entity's WRAM position: OAM biased back by (-8, -16)
    int screen_y = 0;
    bool player  = false;
    bool hide    = false; // first person: you do not see your own body plastered across the lens
};

struct SpriteBatch {
    std::vector<SpriteVertex> vertices; // contact shadows first, then the characters
    int shadow_vertices = 0;
    int quads           = 0;
    // Where the player's character was found, in world units, when a PlayerLocate was given.
    // `player_found` false means no character matched — reported, never substituted.
    bool player_found = false;
    float player_x = 0.0f, player_z = 0.0f;
    int player_match_px      = -1; // how far the match was, in screen pixels; the evidence for it
    int oam_entries_seen     = 0;  // how many were visible; quads may differ if any were rejected
    int entity_owned_entries = 0;  // entries matched to a live entity, rather than spatial fallback
    // How many CHARACTERS those entries were grouped into. A character is drawn from several
    // hardware sprites, and each one is a quad — but they share one world anchor so the picture
    // turns as a whole. Reported next to the entry count, because the two being equal means the
    // grouping found nothing and every sprite is standing on its own again.
    int characters      = 0;
    int actors_resolved = 0; // semantic actors on the shipping path; independent of OAM
    // Groups too wide to be one character, i.e. where the touching heuristic probably merged two.
    int suspect_groups = 0;
};

// Shipping actor mesh. The input is already semantic and exact: each entry is one object and its
// selected two-part metasprite. Tile pixels still address the shared OBJ atlas, but OAM positions,
// touching groups, and nearest-neighbour ownership are absent from this path.
SpriteBatch build_actor_sprite_batch(std::span<const ActorSprite> actors, bool contact_shadows = true,
                                     const RoomMesh* terrain = nullptr);

// DIAGNOSTIC ORACLE ONLY. `oam` is the guest's 160 bytes. `tall` selects 8x16 sprite mode. Sprites parked
// offscreen are skipped, and the count of those actually seen is reported so an empty batch is
// distinguishable from a batch that was never given anything.
// `characters` identifies OAM pieces belonging to each on-screen entity. Unmatched entries still
// use the touching fallback, but they are counted so an incomplete state/OAM match cannot look like
// a complete entity-aware grouping. The player location controls the follow/first-person anchor.
SpriteBatch build_oam_oracle_batch(std::span<const std::uint8_t> oam, bool tall, bool contact_shadows = true,
                                   std::span<const CharacterLocate> characters = {}, const RoomMesh* terrain = nullptr);

} // namespace ffa::world
