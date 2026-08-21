// Geometry for explicit room props that share a cell with its supporting placement.
#pragma once

#include <cstdint>
#include <span>

namespace ffa::world {

struct CellArt;
struct RoomMesh;
struct RoomScene;
class VoxLibrary;

struct PropGeometryStats {
    int model_requests = 0;
    int model_drawn    = 0;
    int model_faces    = 0;
};

PropGeometryStats append_room_props(RoomMesh& mesh, std::span<const std::uint8_t> room_tiles,
                                    std::span<const CellArt> art, const VoxLibrary* models,
                                    std::span<const float> bg_palette_rgb, const RoomScene* room_scene);

} // namespace ffa::world
