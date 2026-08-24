#pragma once

#include <span>
#include <vector>

#include "world/terrain_layout.h"

namespace ffa::world {

float terrain_polygon_signed_twice_area(std::span<const TerrainFacadePoint> polygon);

std::vector<TerrainFacadePoint> clip_terrain_polygon_to_rectangle(std::span<const TerrainFacadePoint> polygon, float x0,
                                                                  float z0, float x1, float z1);

} // namespace ffa::world
