// Builds the renderer-facing scene from either live guest state or decoded ROM room data.
#pragma once

#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <vector>

#include "game/state.h"
#include "render/camera_rig.h"
#include "render/diorama.h"
#include "world/aom_world_mesh.h"
#include "world/diorama_mesh.h"
#include "world/rom_data.h"
#include "world/room_scenes.h"
#include "world/vox_model.h"

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

class LiveGeometryCache;
class NativeActorState;
class NativeObjAtlas;
class NativeObjPaletteState;

struct LiveScene {
    std::shared_ptr<const world::RoomMesh> mesh;
    bool geometry_changed = true;
    world::SpriteBatch sprites;
    std::vector<std::uint8_t> atlas;
    std::uint64_t atlas_revision = 0;
    std::vector<std::uint8_t> tile_atlas;
    std::vector<float> palette_rgb;
    render::SpritePalettePresentation obj_palette_rgb;
    std::vector<world::CellArt> art;
    game::Room room;
    std::vector<render::WorldChunk> world;
    render::RigInput rig{};
    bool uses_private_aom_world = false;
};

// Converts the already-projected, map-space player anchor into the camera rig's complete input.
// Keeping this handoff in one tested operation prevents actor and camera terrain elevation from
// diverging while preserving room framing when no semantic player is present.
render::RigInput make_live_rig_input(const world::SpriteBatch& sprites, std::uint8_t player_facing, float room_center_x,
                                     float room_center_z, int map_key);

LiveScene build_live_scene(const gb::Machine& machine, const game::Snapshot& snap, const world::RomData& world_rom,
                           const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                           std::span<const std::uint8_t> dx_image, NativeActorState& actor_state,
                           const NativeObjAtlas& obj_atlas, NativeObjPaletteState& obj_palette,
                           const render::Look& look, bool hide_player = false, bool dx_colours = true,
                           LiveGeometryCache* geometry_cache           = nullptr,
                           const world::AomWorldMeshLibrary* aom_world = nullptr);

LiveScene build_rom_scene(const world::RomData& world_rom, std::span<const std::uint8_t> dx_image, int map, int room_x,
                          int room_y, const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                          const render::Look& look, std::string& error,
                          const world::AomWorldMeshLibrary* aom_world = nullptr);

// Apply renderer-facing state with the same full-rebuild/atlas-only policy used by live gameplay.
void apply_live_scene(render::Diorama& renderer, const LiveScene& scene);

} // namespace ffa::app
