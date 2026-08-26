#include "world/terrain_layout.h"

#include <algorithm>
#include <array>
#include <filesystem>
#include <map>
#include <system_error>
#include <utility>
#include <vector>

#include "lucent/log.h"
#include "world/terrain_layout_parser.h"
#include "world/terrain_map_topology.h"

namespace fs = std::filesystem;

namespace ffa::world {

bool TerrainLayoutLibrary::load(const fs::path& directory, std::string& error) {
    return load(directory, directory, error);
}

bool TerrainLayoutLibrary::load(const fs::path& topology_directory, const fs::path& overlay_directory,
                                std::string& error) {
    std::map<std::array<int, 3>, TerrainLayout> loaded;
    const auto list_paths = [&](const fs::path& directory, std::vector<fs::path>& paths) {
        std::error_code ec;
        if (!fs::exists(directory, ec)) {
            error = "terrain layout directory does not exist: " + directory.string();
            return false;
        }
        for (const auto& entry : fs::directory_iterator(directory, ec)) {
            if (ec) break;
            if (entry.is_regular_file() && entry.path().extension() == ".terrain") paths.push_back(entry.path());
        }
        if (ec) {
            error = "cannot enumerate terrain layouts in " + directory.string() + ": " + ec.message();
            return false;
        }
        std::ranges::sort(paths);
        return true;
    };

    std::vector<fs::path> topology_paths;
    std::vector<fs::path> overlay_paths;
    if (!list_paths(topology_directory, topology_paths)) return false;
    if (overlay_directory == topology_directory) {
        overlay_paths = topology_paths;
    } else if (!list_paths(overlay_directory, overlay_paths)) {
        return false;
    }

    for (const fs::path& path : topology_paths) {
        int map = -1;
        if (!terrain_layout_parser::parse_map_filename(path, map)) continue;
        std::vector<TerrainSupport> supports;
        std::vector<TerrainClimb> climbs;
        terrain_layout_parser::RoomLayouts rooms;
        if (!terrain_layout_parser::load_map_file(path, supports, climbs, rooms, error) ||
            !TerrainMapTopology::add_views(loaded, map, supports, climbs, path, error)) {
            return false;
        }
        for (const auto& [room, parsed] : rooms) {
            TerrainLayout& view = loaded[{map, room[0], room[1]}];
            view.map            = map;
            view.room_x         = room[0];
            view.room_y         = room[1];
            view.path           = path;
            for (int y = 0; y < kRoomH; ++y) {
                for (int x = 0; x < kRoomW; ++x) {
                    if (const auto level = parsed.cell_level(x, y)) view.set_cell_level(x, y, *level);
                }
            }
            for (const TerrainFacade& facade : parsed.facades()) view.add_facade(facade);
        }
    }
    for (const fs::path& path : overlay_paths) {
        std::array<int, 3> key{};
        int map = -1;
        if (terrain_layout_parser::parse_map_filename(path, map)) continue;
        if (!terrain_layout_parser::parse_room_filename(path, key)) {
            error = "terrain layout filename must be MM-map.terrain or MM-XX-YY.terrain: " + path.filename().string();
            return false;
        }
        TerrainLayout layout;
        if (auto existing = loaded.find(key); existing != loaded.end()) layout = std::move(existing->second);
        if (!terrain_layout_parser::load_room_file(path, key, layout, error)) return false;
        loaded.insert_or_assign(key, std::move(layout));
    }
    if (!TerrainMapTopology::validate_seams(loaded, error)) return false;
    layouts_ = std::move(loaded);
    lucent::info("world", "terrain topology: {} room chunk(s), map supports from {}, room overlays from {}",
                 layouts_.size(), topology_directory.string(), overlay_directory.string());
    return true;
}

const TerrainLayout* TerrainLayoutLibrary::find(int map, int room_x, int room_y) const {
    const auto it = layouts_.find({map, room_x, room_y});
    return it == layouts_.end() ? nullptr : &it->second;
}

} // namespace ffa::world
