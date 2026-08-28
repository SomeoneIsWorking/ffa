// Builds the static visual form of a room the running machine is not currently displaying.
//
// Connected-world streaming needs neighboring rooms, but only the active room exists in WRAM and
// VRAM. The ROM owns the neighbors' room grids and tile pixels; the optional DX image owns their
// palette selectors. Keeping that reconstruction here gives the headless --rom-room path and the
// live neighborhood one authoritative implementation.
#pragma once

#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <vector>

#include "game/state.h"
#include "render/diorama.h"
#include "world/diorama_mesh.h"
#include "world/rom_data.h"
#include "world/room_scenes.h"
#include "world/vox_model.h"

namespace ffa::app {

struct RomRoomScene {
    std::shared_ptr<const world::RoomMesh> mesh;
    std::vector<std::uint8_t> tile_atlas;
    std::vector<float> palette_rgb;
    std::vector<world::CellArt> art;
    game::Room room;
    bool dx_colour = false;
};

RomRoomScene build_rom_room_scene(const world::RomData& rom, std::span<const std::uint8_t> dx_image, int map, int rx,
                                  int ry, const world::CliffEmbeddingLibrary& cliffs,
                                  const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                                  const render::Look& look, std::string& error,
                                  std::span<const float> palette_override = {});

} // namespace ffa::app
