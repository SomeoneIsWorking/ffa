#pragma once

#include <array>
#include <filesystem>
#include <map>
#include <span>
#include <string>

#include "world/terrain_layout.h"

namespace ffa::world {

class TerrainMapTopology {
  public:
    static bool add_views(std::map<std::array<int, 3>, TerrainLayout>& layouts, int map,
                          std::span<const TerrainSupport> supports, std::span<const TerrainClimb> climbs,
                          const std::filesystem::path& path, std::string& error);
    static bool validate_seams(const std::map<std::array<int, 3>, TerrainLayout>& layouts, std::string& error);
};

} // namespace ffa::world
