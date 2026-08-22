#include "world/terrain_layout.h"

#include <algorithm>
#include <charconv>
#include <cmath>
#include <fstream>
#include <sstream>
#include <string_view>
#include <utility>

#include "lucent/log.h"

namespace fs = std::filesystem;

namespace ffa::world {

// Narrow write access for the file parser. Runtime consumers see immutable topology and cannot
// invalidate the loader's overlap/shape invariants after validation.
class TerrainLayoutParserAccess {
  public:
    static void set_cell_level(TerrainLayout& layout, int x, int y, float level) { layout.set_cell_level(x, y, level); }
    static void add_facade(TerrainLayout& layout, TerrainFacade facade) { layout.add_facade(std::move(facade)); }
    static void add_climb(TerrainLayout& layout, TerrainClimb climb) { layout.add_climb(climb); }
};

namespace {

bool parse_int(std::string_view text, int base, int& out) {
    const auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), out, base);
    return ec == std::errc{} && end == text.data() + text.size();
}

bool parse_float(std::string_view text, float& out) {
    const auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), out);
    return ec == std::errc{} && end == text.data() + text.size() && std::isfinite(out);
}

bool parse_filename(const fs::path& path, std::array<int, 3>& key) {
    const std::string stem = path.stem().string();
    return stem.size() == 8 && stem[2] == '-' && stem[5] == '-' &&
           parse_int(std::string_view(stem).substr(0, 2), 16, key[0]) &&
           parse_int(std::string_view(stem).substr(3, 2), 16, key[1]) &&
           parse_int(std::string_view(stem).substr(6, 2), 16, key[2]);
}

bool parse_level_row(std::istringstream& fields, TerrainLayout& out, std::array<bool, kRoomH>& rows,
                     const fs::path& path, int line, std::string& error) {
    int row = -1;
    if (!(fields >> row) || row < 0 || row >= kRoomH || rows[static_cast<std::size_t>(row)]) {
        error = path.string() + ':' + std::to_string(line) + ": level-row needs one unique row in 0..7";
        return false;
    }
    for (int x = 0; x < kRoomW; ++x) {
        std::string token;
        if (!(fields >> token)) {
            error = path.string() + ':' + std::to_string(line) + ": level-row needs exactly 10 values";
            return false;
        }
        if (token == ".") continue;
        float level = 0.0f;
        if (!parse_float(token, level)) {
            error = path.string() + ':' + std::to_string(line) + ": invalid terrain level '" + token + "'";
            return false;
        }
        TerrainLayoutParserAccess::set_cell_level(out, x, row, level);
    }
    std::string extra;
    if (fields >> extra) {
        error = path.string() + ':' + std::to_string(line) + ": level-row has more than 10 values";
        return false;
    }
    rows[static_cast<std::size_t>(row)] = true;
    return true;
}

bool parse_facade_floor(std::string_view floor, TerrainFacade& facade, const fs::path& path, int line,
                        std::string& error) {
    if (!floor.starts_with("floor=$") || !parse_int(floor.substr(7), 16, facade.floor_metatile) ||
        facade.floor_metatile < 0 || facade.floor_metatile > 0xFF) {
        error = path.string() + ':' + std::to_string(line) + ": facade floor must be floor=$NN";
        return false;
    }
    return true;
}

bool finish_facade(TerrainFacade facade, TerrainLayout& out, const fs::path& path, int line, std::string& error) {
    if (facade.source_x < 0 || facade.source_y < 0 || facade.source_cols <= 0 || facade.source_rows <= 0 ||
        facade.source_x + facade.source_cols > kRoomW || facade.source_y + facade.source_rows > kRoomH ||
        !std::isfinite(facade.bottom) || !std::isfinite(facade.top) || facade.top <= facade.bottom) {
        error = path.string() + ':' + std::to_string(line) + ": invalid facade bounds or elevation span";
        return false;
    }
    if (facade.path.size() != 2 && facade.path.size() != static_cast<std::size_t>(facade.source_cols + 1)) {
        error = path.string() + ':' + std::to_string(line) +
                ": facade path needs two endpoints or one boundary point per source column";
        return false;
    }
    for (const TerrainFacadePoint& point : facade.path) {
        if (!std::isfinite(point.x) || !std::isfinite(point.z)) {
            error = path.string() + ':' + std::to_string(line) + ": facade path coordinates must be finite";
            return false;
        }
    }
    for (std::size_t point = 1; point < facade.path.size(); ++point) {
        if (facade.path[point - 1].x == facade.path[point].x && facade.path[point - 1].z == facade.path[point].z) {
            error = path.string() + ':' + std::to_string(line) + ": facade path contains a zero-length segment";
            return false;
        }
    }
    for (int y = facade.source_y; y < facade.source_y + facade.source_rows; ++y) {
        for (int x = facade.source_x; x < facade.source_x + facade.source_cols; ++x) {
            if (out.facade_at_source_cell(x, y) != nullptr) {
                error = path.string() + ':' + std::to_string(line) + ": facade source rectangles overlap";
                return false;
            }
        }
    }
    TerrainLayoutParserAccess::add_facade(out, std::move(facade));
    return true;
}

bool parse_facade(std::istringstream& fields, TerrainLayout& out, const fs::path& path, int line, std::string& error) {
    TerrainFacade facade;
    TerrainFacadePoint start;
    TerrainFacadePoint end;
    std::string floor;
    if (!(fields >> facade.source_x >> facade.source_y >> facade.source_cols >> facade.source_rows >> start.x >>
          start.z >> end.x >> end.z >> facade.bottom >> facade.top >> floor)) {
        error = path.string() + ':' + std::to_string(line) +
                ": facade needs sx sy cols rows wx0 wz0 wx1 wz1 bottom top floor=$NN";
        return false;
    }
    std::string extra;
    if (fields >> extra) {
        error = path.string() + ':' + std::to_string(line) + ": facade has unexpected field '" + extra + "'";
        return false;
    }
    if (!parse_facade_floor(floor, facade, path, line, error)) return false;
    facade.path = {start, end};
    return finish_facade(std::move(facade), out, path, line, error);
}

bool parse_facade_path(std::istringstream& fields, TerrainLayout& out, const fs::path& path, int line,
                       std::string& error) {
    TerrainFacade facade;
    std::string floor;
    if (!(fields >> facade.source_x >> facade.source_y >> facade.source_cols >> facade.source_rows >> facade.bottom >>
          facade.top >> floor) ||
        !parse_facade_floor(floor, facade, path, line, error)) {
        if (error.empty()) {
            error = path.string() + ':' + std::to_string(line) +
                    ": facade-path needs sx sy cols rows bottom top floor=$NN then cols+1 x/z points";
        }
        return false;
    }
    if (facade.source_cols <= 0 || facade.source_cols > kRoomW) {
        error = path.string() + ':' + std::to_string(line) + ": facade-path source column count must be in 1..10";
        return false;
    }
    facade.path.resize(static_cast<std::size_t>(facade.source_cols + 1));
    for (TerrainFacadePoint& point : facade.path) {
        if (!(fields >> point.x >> point.z)) {
            error = path.string() + ':' + std::to_string(line) +
                    ": facade-path needs one x/z boundary point per source column";
            return false;
        }
    }
    std::string extra;
    if (fields >> extra) {
        error = path.string() + ':' + std::to_string(line) + ": facade-path has unexpected field '" + extra + "'";
        return false;
    }
    return finish_facade(std::move(facade), out, path, line, error);
}

bool parse_climb(std::istringstream& fields, TerrainLayout& out, const fs::path& path, int line, std::string& error) {
    TerrainClimb c;
    if (!(fields >> c.guest_x0 >> c.guest_z0 >> c.guest_x1 >> c.guest_z1 >> c.world_x0 >> c.world_z0 >> c.world_x1 >>
          c.world_z1 >> c.bottom >> c.top >> c.half_width)) {
        error = path.string() + ':' + std::to_string(line) +
                ": climb needs gx0 gz0 gx1 gz1 wx0 wz0 wx1 wz1 bottom top half-width";
        return false;
    }
    const float guest_dx = c.guest_x1 - c.guest_x0;
    const float guest_dz = c.guest_z1 - c.guest_z0;
    if (guest_dx * guest_dx + guest_dz * guest_dz <= 0.0f || c.top <= c.bottom || c.half_width <= 0.0f) {
        error = path.string() + ':' + std::to_string(line) + ": invalid climb path or elevation span";
        return false;
    }
    TerrainLayoutParserAccess::add_climb(out, c);
    return true;
}

bool load_layout(const fs::path& path, const std::array<int, 3>& key, TerrainLayout& out, std::string& error) {
    std::ifstream input(path);
    if (!input) {
        error = "cannot read terrain layout " + path.string();
        return false;
    }
    out.map    = key[0];
    out.room_x = key[1];
    out.room_y = key[2];
    out.path   = path;
    std::array<bool, kRoomH> rows{};
    std::string line_text;
    int line = 0;
    while (std::getline(input, line_text)) {
        ++line;
        const std::string content = line_text.substr(0, line_text.find('#'));
        std::istringstream fields(content);
        std::string kind;
        if (!(fields >> kind)) continue;
        if (kind == "level-row") {
            if (!parse_level_row(fields, out, rows, path, line, error)) return false;
        } else if (kind == "facade") {
            if (!parse_facade(fields, out, path, line, error)) return false;
        } else if (kind == "facade-path") {
            if (!parse_facade_path(fields, out, path, line, error)) return false;
        } else if (kind == "climb") {
            if (!parse_climb(fields, out, path, line, error)) return false;
        } else {
            error = path.string() + ':' + std::to_string(line) + ": unknown terrain directive '" + kind + "'";
            return false;
        }
    }
    if (!std::ranges::all_of(rows, [](bool present) { return present; })) {
        error = path.string() + ": terrain layout must contain all 8 level-row directives";
        return false;
    }
    if (out.facades().empty() || out.climbs().empty()) {
        error = path.string() + ": terrain layout needs at least one facade and one climb";
        return false;
    }
    return true;
}

} // namespace

bool TerrainFacade::owns_source_cell(int x, int y) const {
    return x >= source_x && x < source_x + source_cols && y >= source_y && y < source_y + source_rows;
}

std::optional<float> TerrainLayout::cell_level(int x, int y) const {
    if (x < 0 || y < 0 || x >= kRoomW || y >= kRoomH) return std::nullopt;
    return levels_[static_cast<std::size_t>(y * kRoomW + x)];
}

void TerrainLayout::set_cell_level(int x, int y, float level) {
    levels_[static_cast<std::size_t>(y * kRoomW + x)] = level;
}

void TerrainLayout::add_facade(TerrainFacade facade) { facades_.push_back(std::move(facade)); }

void TerrainLayout::add_climb(TerrainClimb climb) { climbs_.push_back(climb); }

const TerrainFacade* TerrainLayout::facade_at_source_cell(int x, int y) const {
    const auto it =
        std::ranges::find_if(facades_, [&](const TerrainFacade& facade) { return facade.owns_source_cell(x, y); });
    return it == facades_.end() ? nullptr : &*it;
}

std::optional<TerrainPoint> TerrainLayout::project_climb(float guest_x, float guest_z) const {
    const TerrainClimb* best = nullptr;
    float best_distance2     = 0.0f;
    float best_t             = 0.0f;
    for (const TerrainClimb& climb : climbs_) {
        const float dx      = climb.guest_x1 - climb.guest_x0;
        const float dz      = climb.guest_z1 - climb.guest_z0;
        const float length2 = dx * dx + dz * dz;
        const float t       = ((guest_x - climb.guest_x0) * dx + (guest_z - climb.guest_z0) * dz) / length2;
        if (t < 0.0f || t > 1.0f) continue;
        const float nearest_x = climb.guest_x0 + dx * t;
        const float nearest_z = climb.guest_z0 + dz * t;
        const float offset_x  = guest_x - nearest_x;
        const float offset_z  = guest_z - nearest_z;
        const float distance2 = offset_x * offset_x + offset_z * offset_z;
        if (distance2 > climb.half_width * climb.half_width || (best != nullptr && distance2 >= best_distance2)) {
            continue;
        }
        best           = &climb;
        best_distance2 = distance2;
        best_t         = t;
    }
    if (best == nullptr) return std::nullopt;
    return TerrainPoint{
        .x        = best->world_x0 + (best->world_x1 - best->world_x0) * best_t,
        .y        = best->bottom + (best->top - best->bottom) * best_t,
        .z        = best->world_z0 + (best->world_z1 - best->world_z0) * best_t,
        .climbing = true,
    };
}

bool TerrainLayoutLibrary::load(const fs::path& directory, std::string& error) {
    std::map<std::array<int, 3>, TerrainLayout> loaded;
    std::error_code ec;
    if (!fs::exists(directory, ec)) {
        error = "terrain layout directory does not exist: " + directory.string();
        return false;
    }
    std::vector<fs::path> paths;
    for (const auto& entry : fs::directory_iterator(directory, ec)) {
        if (ec) break;
        if (entry.is_regular_file() && entry.path().extension() == ".terrain") paths.push_back(entry.path());
    }
    if (ec) {
        error = "cannot enumerate terrain layouts in " + directory.string() + ": " + ec.message();
        return false;
    }
    std::ranges::sort(paths);
    for (const fs::path& path : paths) {
        std::array<int, 3> key{};
        if (!parse_filename(path, key)) {
            error = "terrain layout filename must be MM-XX-YY.terrain: " + path.filename().string();
            return false;
        }
        TerrainLayout layout;
        if (!load_layout(path, key, layout, error)) return false;
        if (!loaded.emplace(key, std::move(layout)).second) {
            error = "duplicate terrain layout key in " + path.string();
            return false;
        }
    }
    layouts_ = std::move(loaded);
    lucent::info("world", "authored terrain topology: {} room chunk(s) from {}", layouts_.size(), directory.string());
    return true;
}

const TerrainLayout* TerrainLayoutLibrary::find(int map, int room_x, int room_y) const {
    const auto it = layouts_.find({map, room_x, room_y});
    return it == layouts_.end() ? nullptr : &it->second;
}

} // namespace ffa::world
