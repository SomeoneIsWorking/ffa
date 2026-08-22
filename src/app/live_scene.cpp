#include "app/live_scene.h"

#include <utility>

#include "app/connected_world.h"
#include "app/live_geometry_cache.h"
#include "app/live_palette.h"
#include "app/live_tile_atlas.h"
#include "app/native_actors.h"
#include "app/rom_room_scene.h"
#include "gb/machine.h"
#include "lucent/log.h"
#include "world/room_patterns.h"

namespace ffa::app {
namespace {

std::vector<world::CellArt> read_live_cell_art(const gb::Machine& machine, bool cgb) {
    const auto vram         = machine.vram();
    const std::uint8_t scx  = machine.peek(0xFF43);
    const std::uint8_t scy  = machine.peek(0xFF42);
    const bool tile_aligned = (scx % 8) == 0 && (scy % 8) == 0;
    if (!tile_aligned) {
        lucent::warn("render",
                     "BG scroll (SCX={}, SCY={}) is not tile-aligned, so a room cell straddles two "
                     "tilemap entries and no art can be taken per cell — the diorama renders "
                     "untextured. This is a mid-scroll frame, not a fixed room.",
                     scx, scy);
        return {};
    }
    if (vram.size() < 0x2000) {
        lucent::warn("render", "VRAM is {} bytes, too small to read a tilemap from", vram.size());
        return {};
    }

    const std::uint8_t lcdc = machine.peek(0xFF40);
    const std::size_t map   = (lcdc & 0x08) ? 0x1C00 : 0x1800;
    const int tx0 = scx / 8, ty0 = scy / 8;
    std::vector<world::CellArt> art(world::kRoomW * world::kRoomH);
    for (int cy = 0; cy < world::kRoomH; ++cy) {
        for (int cx = 0; cx < world::kRoomW; ++cx) {
            world::CellArt& cell = art[cy * world::kRoomW + cx];
            for (int q = 0; q < 4; ++q) {
                const int tx             = (tx0 + cx * 2 + (q % 2)) & 31;
                const int ty             = (ty0 + cy * 2 + q / 2) & 31;
                const std::size_t offset = map + static_cast<std::size_t>(ty) * 32 + tx;
                const std::uint8_t attr  = cgb ? vram[0x2000 + offset] : 0;
                cell.sub[q].tile    = static_cast<std::uint16_t>(vram[offset] + ((cgb && (attr & 0x08)) ? 256 : 0));
                cell.sub[q].palette = static_cast<std::uint8_t>(attr & 0x07);
                cell.sub[q].flip_x  = (attr & 0x20) != 0;
                cell.sub[q].flip_y  = (attr & 0x40) != 0;
            }
        }
    }
    return art;
}

} // namespace

LiveScene build_live_scene(const gb::Machine& machine, const game::Snapshot& snap, const world::RomData& world_rom,
                           const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                           std::span<const std::uint8_t> dx_image, NativeActorState& actor_state,
                           const render::Look& look, bool hide_player, bool dx_colours,
                           LiveGeometryCache* geometry_cache) {
    LiveScene scene;
    scene.room = snap.room;

    auto palettes         = build_live_palette(machine, dx_colours);
    scene.palette_rgb     = std::move(palettes.background);
    scene.obj_palette_rgb = std::move(palettes.objects);
    scene.art             = read_live_cell_art(machine, palettes.cgb_hardware);
    auto atlases          = build_live_tile_atlases(machine);
    scene.tile_atlas      = std::move(atlases.background);
    scene.atlas           = std::move(atlases.objects);

    scene.mesh = geometry_cache ? geometry_cache->find(scene.room, scene.art, scene.tile_atlas, scene.palette_rgb,
                                                       look.ambient_occlusion)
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
            look.ambient_occlusion, models.empty() ? nullptr : &models, scene.palette_rgb, room_scene));
        if (geometry_cache) {
            geometry_cache->store(scene.mesh, scene.room, scene.art, scene.tile_atlas, scene.palette_rgb,
                                  look.ambient_occlusion);
        }
    }

    NativeActorResult native = actor_state.resolve(snap, machine.wram(), machine.peek(0xC0AC));
    for (auto& actor : native.actors) actor.hide = actor.player && hide_player;
    scene.sprites = world::build_actor_sprite_batch(native.actors, look.contact_shadows, scene.mesh.get());
    if (native.unresolved != 0) {
        lucent::error("render", "native actor renderer resolved {} of {} on-screen object(s); {} are MISSING",
                      native.actors.size(), native.requested, native.unresolved);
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

    const auto& player      = snap.player_entity();
    scene.rig.have_player   = scene.sprites.player_found;
    scene.rig.player_x      = scene.sprites.player_x;
    scene.rig.player_z      = scene.sprites.player_z;
    scene.rig.facing_known  = render::yaw_for_facing(player.facing(), scene.rig.facing_yaw);
    scene.rig.room_center_x = origin_x + world::kRoomW * 0.5f;
    scene.rig.room_center_z = origin_z + world::kRoomH * 0.5f;
    scene.rig.map_key       = in_world ? snap.room.map : -1;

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
    }
    return scene;
}

LiveScene build_rom_scene(const world::RomData& world_rom, std::span<const std::uint8_t> dx_image, int map, int room_x,
                          int room_y, const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                          const render::Look& look, std::string& error) {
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
        scene.world = build_connected_world(world_rom, dx_image, rooms, models, look, map, room_x, room_y, scene.mesh,
                                            scene.tile_atlas, scene.palette_rgb, error);
        if (scene.world.empty()) scene.mesh.reset();
    }
    lucent::info("render", "room built from the ROM: map ${:02x} ({},{}), {}", map, room_x, room_y,
                 decoded.dx_colour ? "DX colour from bank $10/$12" : "DMG shades (no DX image)");
    return scene;
}

} // namespace ffa::app
