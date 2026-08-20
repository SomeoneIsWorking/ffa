// Geometry operations owned by exact manual room scenes.
#pragma once

#include <span>
#include <vector>

#include "world/diorama_mesh.h"

namespace ffa::world {

void push_standing_art(std::vector<Vertex>& out, const float base[3], const float right[3], const float up[3],
                       const float normal[3], const CellArt* art, int cols, int rows, float shade,
                       bool camera_facing = false);

void apply_manual_levels(RoomMesh& mesh);
void append_manual_scene_finishes(RoomMesh& mesh, std::span<const CellArt> art, float shade);

} // namespace ffa::world
