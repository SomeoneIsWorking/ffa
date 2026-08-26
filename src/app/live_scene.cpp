#include "app/live_scene.h"

#include <array>
#include <cstddef>
#include <format>
#include <limits>
#include <numeric>
#include <utility>

#include "app/connected_world.h"
#include "app/live_geometry_cache.h"
#include "app/native_actors.h"
#include "app/native_background.h"
#include "app/native_obj_atlas.h"
#include "app/native_obj_palette.h"
#include "app/rom_room_scene.h"
#include "gb/machine.h"
#include "lucent/log.h"
#include "world/actor_terrain.h"
#include "world/room_patterns.h"

namespace ffa::app {
namespace {

constexpr std::size_t kBackgroundGraphicsTileMappingOffset = 0x1070; // WRAM bank 1, $d070
static_assert(kNativeObjRasterTransitionCapacity == render::kSpriteRasterTransitionCapacity);

void frame_room_geometry(render::RigInput& input, const world::RoomMesh& mesh, float origin_x, float origin_z) {
    if (mesh.vertices.empty()) return;
    float min_x = std::numeric_limits<float>::max();
    float min_y = std::numeric_limits<float>::max();
    float min_z = std::numeric_limits<float>::max();
    float max_x = std::numeric_limits<float>::lowest();
    float max_y = std::numeric_limits<float>::lowest();
    float max_z = std::numeric_limits<float>::lowest();
    for (const world::Vertex& vertex : mesh.vertices) {
        min_x = std::min(min_x, vertex.x);
        min_y = std::min(min_y, vertex.y);
        min_z = std::min(min_z, vertex.z);
        max_x = std::max(max_x, vertex.x);
        max_y = std::max(max_y, vertex.y);
        max_z = std::max(max_z, vertex.z);
    }
    input.room_center_x = origin_x + std::midpoint(min_x, max_x);
    input.room_center_y = std::midpoint(min_y, max_y);
    input.room_center_z = origin_z + std::midpoint(min_z, max_z);
}

std::array<NativeBackgroundAnimatedTile, 8> presented_two_frame_tiles(const gb::Machine& machine,
                                                                      const NativeObjAtlas& atlas) {
    std::array<NativeBackgroundAnimatedTile, 8> tiles{};
    const auto wram = machine.wram();
    if (wram.size() < kBackgroundGraphicsTileMappingOffset + tiles.size()) return tiles;

    for (std::size_t logical_tile = 0; logical_tile < tiles.size(); ++logical_tile) {
        const auto physical_tile  = wram[kBackgroundGraphicsTileMappingOffset + logical_tile];
        const auto& presented     = atlas.tile(0, physical_tile);
        tiles[logical_tile].raw   = presented.raw;
        tiles[logical_tile].valid = presented.valid;
    }
    return tiles;
}

} // namespace

render::RigInput make_live_rig_input(const world::SpriteBatch& sprites, std::uint8_t player_facing, float room_center_x,
                                     float room_center_z, int map_key) {
    render::RigInput input;
    input.have_player   = sprites.player_found;
    input.player_x      = sprites.player_x;
    input.player_y      = sprites.player_y;
    input.player_z      = sprites.player_z;
    input.facing_known  = render::yaw_for_facing(player_facing, input.facing_yaw);
    input.room_center_x = room_center_x;
    input.room_center_z = room_center_z;
    input.map_key       = map_key;
    return input;
}

LiveScene build_live_scene(const gb::Machine& machine, const game::Snapshot& snap, const world::RomData& world_rom,
                           const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                           std::span<const std::uint8_t> dx_image, NativeActorState& actor_state,
                           const NativeObjAtlas& obj_atlas, NativeObjPaletteState& obj_palette,
                           const render::Look& look, bool hide_player, bool dx_colours,
                           LiveGeometryCache* geometry_cache, const world::AomWorldMeshLibrary* aom_world) {
    LiveScene scene;
    scene.room = snap.room;

    // SameBoy's power-on WRAM is intentionally unspecified. Before the ROM has loaded its first
    // map, the room bytes can name arbitrary maps and coordinates for many frames; they are not a
    // rejected room and must not become one error per presentation step. Once the ROM publishes a
    // coordinate inside its decoded map tables, the exact native reconstruction below owns every
    // further acceptance or refusal.
    if (!room_is_in_map(world_rom, snap.room.map, snap.room.x, snap.room.y)) return scene;

    NativeBackground background;
    std::string native_error;
    const auto two_frame_tiles = presented_two_frame_tiles(machine, obj_atlas);
    if (!build_native_background(world_rom, snap.room, dx_image, machine.wram(), two_frame_tiles, dx_colours,
                                 background, native_error)) {
        lucent::error("render", "native background rejected the active room: {}", native_error);
        return scene;
    }
    scene.palette_rgb = std::move(background.palette_rgb);
    scene.art         = std::move(background.art);
    scene.tile_atlas  = std::move(background.tile_atlas);
    const auto pixels = obj_atlas.decoded_pixels();
    scene.atlas.assign(pixels.begin(), pixels.end());
    scene.atlas_revision = obj_atlas.revision();
    NativeObjPalette object_palette;
    const NativeObjStaticPaletteStatus palette_status =
        obj_palette.resolve_presentable(machine.wram(), object_palette, native_error);
    if (palette_status != NativeObjStaticPaletteStatus::kReady) {
        if (palette_status == NativeObjStaticPaletteStatus::kUnavailableFirst)
            lucent::error("render", "native OBJ palette rejected the active state: {}", native_error);
        return scene;
    }
    scene.obj_palette_rgb.static_rgb       = object_palette.rgb;
    scene.obj_palette_rgb.leading_rgb      = object_palette.raster.leading_rgb;
    scene.obj_palette_rgb.transition_count = object_palette.raster.transition_count;
    scene.obj_palette_rgb.raster_active    = object_palette.raster.active;
    for (std::size_t transition = 0; transition < object_palette.raster.transitions.size(); ++transition) {
        scene.obj_palette_rgb.transitions[transition].first_scanline =
            object_palette.raster.transitions[transition].first_scanline;
        scene.obj_palette_rgb.transitions[transition].last_scanline =
            object_palette.raster.transitions[transition].last_scanline;
        scene.obj_palette_rgb.transitions[transition].rgb = object_palette.raster.transitions[transition].rgb;
    }

    scene.mesh = geometry_cache ? geometry_cache->find(scene.room, scene.art, scene.palette_rgb, look.ambient_occlusion)
                                : nullptr;
    scene.geometry_changed = !scene.mesh;
    if (!scene.mesh) {
        const world::RoomScene* room_scene = rooms.find(snap.room.map, snap.room.x, snap.room.y);
        world::RoomScene synthesized;
        if (!room_scene) {
            synthesized =
                world::synthesize_room_scene(snap.room.map, snap.room.x, snap.room.y, snap.room.tiles, &world_rom);
            room_scene = &synthesized;
        }
        scene.mesh = std::make_shared<world::RoomMesh>(world::build_room_mesh(
            snap.room.tiles, world_rom.metatiles(snap.room.map), scene.art, nullptr, snap.room.map, scene.tile_atlas,
            look.ambient_occlusion, models.empty() ? nullptr : &models, scene.palette_rgb, room_scene,
            rooms.terrain(snap.room.map, snap.room.x, snap.room.y)));
        if (geometry_cache) {
            geometry_cache->store(scene.mesh, scene.room, scene.art, scene.palette_rgb, look.ambient_occlusion);
        }
    }

    NativeActorResult native = actor_state.resolve(snap, machine.wram(), machine.peek(0xC0AC));
    const auto metatiles     = world_rom.metatiles(snap.room.map);
    for (auto& actor : native.actors) {
        actor.hide    = actor.player && hide_player;
        actor.on_vine = world::actor_is_on_vine(actor.foot_x, actor.foot_y, snap.room.tiles, metatiles);
    }
    scene.sprites = world::build_actor_sprite_batch(native.actors, look.contact_shadows, scene.mesh.get());
    if (native.unresolved != 0) {
        lucent::error("render", "native actor renderer resolved {} of {} on-screen object(s); {} are MISSING",
                      native.actors.size(), native.requested, native.unresolved);
    }
    std::string missing_tiles;
    for (int slot = 0; slot < kNativeObjTiles; ++slot) {
        if (!scene.sprites.referenced_tiles.test(static_cast<std::size_t>(slot))) continue;
        if (obj_atlas.renderable(slot / 256, static_cast<std::uint8_t>(slot))) continue;
        if (!missing_tiles.empty()) missing_tiles += " ";
        missing_tiles += std::format("${:03x}", slot);
    }
    if (!missing_tiles.empty() || !obj_atlas.healthy()) {
        lucent::error("render", "native OBJ atlas lacks actor tile provenance: {}{}", missing_tiles,
                      obj_atlas.healthy() ? "" : std::format(" ({})", obj_atlas.last_error()));
        scene.sprites.vertices.clear();
        scene.sprites.quads = 0;
    }

    const bool in_world  = room_is_in_map(world_rom, snap.room.map, snap.room.x, snap.room.y);
    const float origin_x = in_world ? static_cast<float>(snap.room.x * world::kRoomW) : 0.0f;
    const float origin_z = in_world ? static_cast<float>(snap.room.y * world::kRoomH) : 0.0f;
    for (auto& vertex : scene.sprites.vertices) {
        vertex.x += origin_x;
        vertex.z += origin_z;
    }
    if (scene.sprites.player_found) {
        scene.sprites.player_x += origin_x;
        scene.sprites.player_z += origin_z;
    }

    scene.rig = make_live_rig_input(scene.sprites, snap.player_entity().facing(), origin_x + world::kRoomW * 0.5f,
                                    origin_z + world::kRoomH * 0.5f, in_world ? snap.room.map : -1);
    if (scene.mesh) frame_room_geometry(scene.rig, *scene.mesh, origin_x, origin_z);
    const auto private_visual =
        aom_world != nullptr ? aom_world->find(snap.room.map, snap.room.x, snap.room.y) : nullptr;
    scene.uses_private_aom_world = private_visual != nullptr;
    if (scene.uses_private_aom_world) {
        const float sample_x = scene.rig.have_player ? scene.rig.player_x : scene.rig.room_center_x;
        const float sample_z = scene.rig.have_player ? scene.rig.player_z : scene.rig.room_center_z;
        if (const auto height = aom_world->height_at(snap.room.map, snap.room.x, snap.room.y, sample_x, sample_z)) {
            if (scene.rig.have_player) scene.rig.player_y = *height;
            else scene.rig.room_center_y = *height;
        }
    }

    if (!scene.geometry_changed) return scene;
    if (!in_world) {
        scene.world.push_back({scene.mesh, scene.tile_atlas, scene.palette_rgb, 0.0f, 0.0f});
        return scene;
    }

    std::string world_error;
    scene.world = build_connected_world(world_rom, dx_colours ? dx_image : std::span<const std::uint8_t>{}, rooms,
                                        models, look, snap.room.map, snap.room.x, snap.room.y, scene.mesh,
                                        scene.tile_atlas, scene.palette_rgb, world_error);
    if (scene.world.empty()) {
        lucent::error("render", "connected world build failed: {}", world_error);
        scene.mesh.reset();
    } else if (private_visual) {
        scene.world = {{.mesh = private_visual}};
    }
    return scene;
}

LiveScene build_rom_scene(const world::RomData& world_rom, std::span<const std::uint8_t> dx_image, int map, int room_x,
                          int room_y, const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                          const render::Look& look, std::string& error, const world::AomWorldMeshLibrary* aom_world) {
    LiveScene scene;
    RomRoomScene decoded = build_rom_room_scene(world_rom, dx_image, map, room_x, room_y, rooms, models, look, error);
    scene.mesh           = std::move(decoded.mesh);
    scene.tile_atlas     = std::move(decoded.tile_atlas);
    scene.palette_rgb    = std::move(decoded.palette_rgb);
    scene.art            = std::move(decoded.art);
    scene.room           = decoded.room;
    scene.rig.room_center_x = static_cast<float>(room_x * world::kRoomW) + world::kRoomW * 0.5f;
    scene.rig.room_center_z = static_cast<float>(room_y * world::kRoomH) + world::kRoomH * 0.5f;
    scene.rig.map_key       = map;
    if (scene.mesh) {
        frame_room_geometry(scene.rig, *scene.mesh, static_cast<float>(room_x * world::kRoomW),
                            static_cast<float>(room_y * world::kRoomH));
    }
    if (scene.mesh) {
        scene.world = build_connected_world(world_rom, dx_image, rooms, models, look, map, room_x, room_y, scene.mesh,
                                            scene.tile_atlas, scene.palette_rgb, error);
        if (scene.world.empty()) scene.mesh.reset();
        if (scene.mesh && aom_world != nullptr) {
            if (const auto private_visual = aom_world->find(map, room_x, room_y)) {
                scene.world                  = {{.mesh = private_visual}};
                scene.uses_private_aom_world = true;
                if (const auto height =
                        aom_world->height_at(map, room_x, room_y, scene.rig.room_center_x, scene.rig.room_center_z)) {
                    scene.rig.room_center_y = *height;
                }
            }
        }
    }
    lucent::info("render", "room built from the ROM: map ${:02x} ({},{}), {}", map, room_x, room_y,
                 decoded.dx_colour ? "DX colour from bank $10/$12" : "DMG shades (no DX image)");
    return scene;
}

void apply_live_scene(render::Diorama& renderer, const LiveScene& scene) {
    if (scene.geometry_changed) renderer.set_world(scene.world);
    if (!scene.uses_private_aom_world) {
        renderer.update_world_chunk_visuals(static_cast<float>(scene.room.x * world::kRoomW),
                                            static_cast<float>(scene.room.y * world::kRoomH), scene.tile_atlas,
                                            scene.palette_rgb);
    }
    renderer.set_sprites(scene.sprites, scene.atlas, scene.atlas_revision, scene.obj_palette_rgb);
}

} // namespace ffa::app
