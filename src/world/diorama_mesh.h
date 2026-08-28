// Turns a room into diorama geometry.
//
// A room is 10x8 metatiles, each 16x16 px, and one metatile is one world unit. All authored spatial
// surfaces use the shared 1/16-cell voxel lattice. Its exact manual scene (world/room_scenes.h) may
// leave the game's picture flat, stand it up unchanged, or place a named hand-authored voxel model
// from its own file.
//
// Object volume comes from named .vox assets or explicit scene placements. Outdoor ground may also
// receive the immutable map-wide CliffEmbedding profile derived before rooms are streamed; a room
// never infers its own elevation from local pixels.
//
// Cells without a placement are counted separately from cells with a terrain profile. This keeps
// the authoring report honest now that "no object placement" no longer necessarily means flat.
#pragma once

#include <array>
#include <bitset>
#include <cstdint>
#include <optional>
#include <span>
#include <vector>

#include "world/cliff_embedding.h"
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
// This is resolved presentation art, independent of where it came from. The shipping room path
// reconstructs it from the executed image, live room/metatile state, and the DX patch's semantic
// WRAM selectors; extraction fixtures may supply an independently captured answer. Mesh generation
// never reads a guest tilemap or interprets per-map ROM indices as live cache slots.
struct CellArt {
    struct Sub {
        std::uint16_t tile   = 0; // slot in the supplied 512-slot GPU atlas contract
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
    std::optional<CliffSurfaceCell> surface;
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
    // Kept separate from the sampled terrain raster so source-projected terrain can evaluate its
    // exact continuous profile at actor feet without losing an explicitly walkable model above it.
    std::array<float, kSurfaceW * kSurfaceH> model_walk_surface{};
    // Copied into the built chunk so terrain geometry and every later actor/camera projection use
    // the same authored coordinate transform even after the source asset loader goes out of scope.
    std::optional<TerrainLayout> terrain_layout;

    float walk_height_at(float x, float z) const;
    TerrainPoint project_guest(float x, float z, bool on_vine) const;

    // Placement coverage and globally profiled terrain are independent and reported separately.
    int authored_cells   = 0;
    int unauthored_cells = 0;
    int profiled_cells   = 0;
    int standing_objects = 0;

    // Hand-woven models: how many cells asked for one, how many got one, and how many faces they
    // came to. Requested and drawn differing means a model was named and not found, and those
    // objects fell back to the game's pixels — which looks like a badly woven model rather than a
    // missing one unless it is said.
    int model_requests                   = 0;
    int model_drawn                      = 0;
    int model_faces                      = 0;
    int terrain_backdrops                = 0;
    int terrain_backdrop_cells           = 0;
    int terrain_facades                  = 0;
    int terrain_facade_segments          = 0;
    int terrain_facade_source_cells      = 0;
    int terrain_facade_vertices          = 0;
    int terrain_diagonal_facade_segments = 0;
    int terrain_supports                 = 0;
    int terrain_support_triangles        = 0;
    int terrain_support_vertices         = 0;
    float terrain_support_projected_area = 0.0f;
    int terrain_support_skirt_edges      = 0;
    int terrain_support_skirt_vertices   = 0;
};

// Each 16x16 metatile becomes four textured 8x8 quads so the game's own artwork lands on the
// geometry — that is what makes this a diorama rather than coloured boxes.
//
// `room_scene` decides the shipping FORM of each exact cell. `shapes` remains only as a test seam
// for the shared placement grammar; a non-null room scene is authoritative and never falls through
// to it. `art` decides what is drawn, one resolved entry per cell. Passing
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
                         const RoomScene* room_scene = nullptr, const TerrainLayout* terrain_layout = nullptr);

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
    float guest_y; // original 160x144 presentation Y, preserved through the HD-2D transform
};

// One native actor resolved from the ROM's metasprite tables. `foot_x/foot_y` are the object's WRAM
// coordinates and already name the 16px metasprite baseline (the hardware subtracts OAM's 16px Y
// bias during presentation). The two tiles are the 8x16 pieces selected by setMetaspriteForObject.
// The renderer never groups hardware sprites: one semantic object enters and one billboard comes
// out. `on_vine` is the game's metatile-attribute predicate, not proximity to enhanced geometry.
struct ActorSprite {
    int slot                = 0;
    int foot_x              = 0;
    int foot_y              = 0;
    std::uint8_t tile_left  = 0;
    std::uint8_t tile_right = 0;
    std::uint8_t attr_left  = 0;
    std::uint8_t attr_right = 0;
    bool player             = false;
    bool hide               = false;
    bool on_vine            = false;
    // Native sessions already live in continuous world coordinates and do not need the guest
    // room-pixel projection adapter. When present this is the authoritative feet position.
    std::optional<TerrainPoint> world_position;
};

struct SpriteBatch {
    std::vector<SpriteVertex> vertices; // contact shadows first, then the characters
    int shadow_vertices = 0;
    int quads           = 0;
    // The player anchor comes directly from semantic object slot 4 and its terrain projection.
    // `player_found` false is a missing semantic actor and is reported rather than substituted from
    // changing pixel bounds.
    bool player_found = false;
    float player_x = 0.0f, player_y = 0.0f, player_z = 0.0f;
    int actors_resolved = 0;
    // The exact atlas slots addressed by the UV builder below. Native atlas coverage checks this
    // result instead of duplicating 8x16/even-tile/flip rules in the app layer.
    std::bitset<512> referenced_tiles;
};

// Shipping actor mesh. The input is already semantic and exact: each entry is one object and its
// selected two-part metasprite. Tile pixels address the native CPU-owned OBJ atlas, but OAM positions,
// touching groups, and nearest-neighbour ownership are absent from this path. Original screen Y is
// retained per vertex because DX palette raster effects follow LCD scanlines, not world height.
SpriteBatch build_actor_sprite_batch(std::span<const ActorSprite> actors, bool contact_shadows = true,
                                     const RoomMesh* terrain = nullptr);

} // namespace ffa::world
