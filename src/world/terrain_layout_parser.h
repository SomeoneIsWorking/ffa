#pragma once

#include <array>
#include <filesystem>
#include <map>
#include <string>
#include <vector>

#include "world/terrain_layout.h"

namespace ffa::world::terrain_layout_parser {

using RoomLayouts = std::map<std::array<int, 2>, TerrainLayout>;

bool parse_room_filename(const std::filesystem::path& path, std::array<int, 3>& key);
bool parse_map_filename(const std::filesystem::path& path, int& map);

bool load_room_file(const std::filesystem::path& path, const std::array<int, 3>& key, TerrainLayout& out,
                    std::string& error);
bool load_map_file(const std::filesystem::path& path, std::vector<TerrainSupport>& supports,
                   std::vector<TerrainClimb>& climbs, RoomLayouts& rooms, std::string& error);

} // namespace ffa::world::terrain_layout_parser
