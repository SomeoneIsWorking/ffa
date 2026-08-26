#include "world/room_scenes.h"

#include "lucent/log.h"

#include <algorithm>
#include <charconv>
#include <fstream>
#include <set>
#include <sstream>
#include <string_view>

namespace fs = std::filesystem;

namespace ffa::world {
namespace {

bool parse_number(std::string_view text, int base, int& out) {
    const auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), out, base);
    return ec == std::errc{} && end == text.data() + text.size();
}

bool parse_filename(const fs::path& path, std::array<int, 3>& key) {
    const std::string stem = path.stem().string();
    if (stem.size() != 8 || stem[2] != '-' || stem[5] != '-') return false;
    return parse_number(std::string_view(stem).substr(0, 2), 16, key[0]) &&
           parse_number(std::string_view(stem).substr(3, 2), 16, key[1]) &&
           parse_number(std::string_view(stem).substr(6, 2), 16, key[2]);
}

bool parse_coordinate(std::string_view token, int& x, int& y) {
    const std::size_t comma = token.find(',');
    if (comma == std::string_view::npos) return false;
    return parse_number(token.substr(0, comma), 10, x) && parse_number(token.substr(comma + 1), 10, y) && x >= 0 &&
           x < kRoomW && y >= 0 && y < kRoomH;
}

bool load_scene(const fs::path& path, const std::array<int, 3>& key, RoomScene& out, std::string& error) {
    std::ifstream input(path);
    if (!input) {
        error = "cannot read room scene " + path.string();
        return false;
    }

    out.map    = key[0];
    out.room_x = key[1];
    out.room_y = key[2];
    out.path   = path;

    std::string line;
    int line_number = 0;
    while (std::getline(input, line)) {
        ++line_number;
        const std::size_t comment = line.find('#');
        const std::string content = line.substr(0, comment);
        std::istringstream fields(content);
        std::string first;
        if (!(fields >> first)) continue;
        const bool is_prop     = first == "prop";
        std::string coordinate = first;
        if (is_prop && !(fields >> coordinate)) {
            error = path.string() + ':' + std::to_string(line_number) + ": prop needs a cell coordinate";
            return false;
        }

        int x = 0, y = 0;
        if (!parse_coordinate(coordinate, x, y)) {
            error = path.string() + ':' + std::to_string(line_number) + ": cell must be x,y within the 10x8 room";
            return false;
        }

        std::string remainder;
        std::getline(fields >> std::ws, remainder);
        int ignored_map = 0, metatile = -1;
        ShapeSpec spec;
        std::string parse_error;
        if (!parse_shape_line("00 " + remainder, line_number, ignored_map, metatile, spec, parse_error)) {
            error = path.string() + ": " + parse_error;
            return false;
        }
        if (metatile < 0) {
            error = path.string() + ':' + std::to_string(line_number) + ": placement needs an expected $NN metatile";
            return false;
        }

        if (is_prop) {
            if (spec.shape != Shape::kModel) {
                error = path.string() + ':' + std::to_string(line_number) + ": prop must name a model placement";
                return false;
            }
            if (spec.paint != ShapeSpec::Paint::kGame && spec.paint != ShapeSpec::Paint::kOwn) {
                error = path.string() + ':' + std::to_string(line_number) +
                        ": prop paint must be game or own; tile/front painting belongs to a cell placement";
                return false;
            }
            if (!spec.group.empty() || spec.floor_metatile >= 0 || spec.top_metatile >= 0 || spec.walk_surface) {
                error = path.string() + ':' + std::to_string(line_number) +
                        ": prop cannot group, replace the floor, paint a facade top, or provide a walk surface";
                return false;
            }
            out.props.push_back({{static_cast<std::uint8_t>(metatile), std::move(spec)}, x, y});
            continue;
        }

        const std::size_t index = static_cast<std::size_t>(y) * kRoomW + x;
        if (out.cells[index]) {
            error = path.string() + ':' + std::to_string(line_number) + ": duplicate cell " + coordinate;
            return false;
        }
        out.cells[index] = RoomPlacement{static_cast<std::uint8_t>(metatile), std::move(spec)};
    }
    return true;
}

} // namespace

const RoomPlacement* RoomScene::find(int cell_x, int cell_y, std::uint8_t actual_metatile) const {
    if (cell_x < 0 || cell_y < 0 || cell_x >= kRoomW || cell_y >= kRoomH) return nullptr;
    const auto& placement = cells[static_cast<std::size_t>(cell_y) * kRoomW + cell_x];
    if (!placement || placement->expected_metatile != actual_metatile) return nullptr;
    return &*placement;
}

bool RoomSceneLibrary::load(const fs::path& directory, std::string& error) {
    std::map<std::array<int, 3>, RoomScene> loaded;
    std::error_code ec;
    if (!fs::exists(directory, ec)) {
        error = "room scene directory does not exist: " + directory.string();
        return false;
    }

    std::vector<fs::path> paths;
    for (const auto& entry : fs::directory_iterator(directory, ec)) {
        if (ec) break;
        if (entry.is_regular_file() && entry.path().extension() == ".scene") paths.push_back(entry.path());
    }
    if (ec) {
        error = "cannot enumerate room scenes in " + directory.string() + ": " + ec.message();
        return false;
    }
    std::ranges::sort(paths);

    int placements = 0, props = 0;
    for (const fs::path& path : paths) {
        std::array<int, 3> key{};
        if (!parse_filename(path, key)) {
            error = "room scene filename must be MM-XX-YY.scene: " + path.filename().string();
            return false;
        }
        RoomScene scene;
        if (!load_scene(path, key, scene, error)) return false;
        for (const auto& cell : scene.cells) placements += cell.has_value();
        props += static_cast<int>(scene.props.size());
        if (!loaded.emplace(key, std::move(scene)).second) {
            error = "duplicate room scene key in " + path.string();
            return false;
        }
    }

    scenes_          = std::move(loaded);
    terrain_         = TerrainLayoutLibrary{};
    placement_count_ = placements;
    prop_count_      = props;
    lucent::info("world", "manual room scenes: {} room(s), {} explicit cell placement(s), {} overlay prop(s) from {}",
                 scenes_.size(), placement_count_, prop_count_, directory.string());
    return true;
}

bool RoomSceneLibrary::load(const fs::path& directory, const fs::path& terrain_topology_directory, std::string& error) {
    RoomSceneLibrary loaded_scenes;
    if (!loaded_scenes.load(directory, error)) return false;

    TerrainLayoutLibrary terrain;
    if (!terrain.load(terrain_topology_directory, directory.parent_path() / "terrain", error)) return false;

    scenes_          = std::move(loaded_scenes.scenes_);
    terrain_         = std::move(terrain);
    placement_count_ = loaded_scenes.placement_count_;
    prop_count_      = loaded_scenes.prop_count_;
    return true;
}

const RoomScene* RoomSceneLibrary::find(int map, int room_x, int room_y) const {
    const auto it = scenes_.find({map, room_x, room_y});
    return it == scenes_.end() ? nullptr : &it->second;
}

const TerrainLayout* RoomSceneLibrary::terrain(int map, int room_x, int room_y) const {
    return terrain_.find(map, room_x, room_y);
}

std::vector<std::string> RoomSceneLibrary::model_names() const {
    std::set<std::string> names;
    for (const auto& [key, scene] : scenes_) {
        (void)key;
        for (const auto& cell : scene.cells) {
            if (cell && cell->spec.shape == Shape::kModel) names.insert(cell->spec.model);
        }
        for (const auto& prop : scene.props) names.insert(prop.spec.model);
    }
    return {names.begin(), names.end()};
}

} // namespace ffa::world
