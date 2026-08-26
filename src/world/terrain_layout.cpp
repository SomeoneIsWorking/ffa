#include "world/terrain_layout.h"

#include <algorithm>
#include <charconv>
#include <cmath>
#include <fstream>
#include <numeric>
#include <set>
#include <span>
#include <sstream>
#include <string_view>
#include <utility>

#include "lucent/log.h"
#include "world/terrain_map_topology.h"
#include "world/terrain_polygon.h"

namespace fs = std::filesystem;

namespace ffa::world {

// Narrow write access for the file parser. Runtime consumers see immutable topology and cannot
// invalidate the loader's overlap/shape invariants after validation.
class TerrainLayoutParserAccess {
  public:
    static void set_cell_level(TerrainLayout& layout, int x, int y, float level) { layout.set_cell_level(x, y, level); }
    static void add_facade(TerrainLayout& layout, TerrainFacade facade) { layout.add_facade(std::move(facade)); }
    static void add_climb(TerrainLayout& layout, TerrainClimb climb) { layout.add_climb(climb); }
    static void add_support(TerrainLayout& layout, TerrainSupport support) { layout.add_support(std::move(support)); }
    static void set_backdrop(TerrainLayout& layout, TerrainBackdrop backdrop) { layout.set_backdrop(backdrop); }
    static bool set_support_closure(TerrainLayout& layout, std::string_view name, bool close_unfacaded_edges) {
        return layout.set_support_closure(name, close_unfacaded_edges);
    }
    static void set_complete_levels(TerrainLayout& layout) { layout.owns_all_cell_levels_ = true; }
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

bool parse_map_filename(const fs::path& path, int& map) {
    const std::string stem = path.stem().string();
    return stem.size() == 6 && stem.ends_with("-map") && parse_int(std::string_view(stem).substr(0, 2), 16, map);
}

float turn(const TerrainFacadePoint& a, const TerrainFacadePoint& b, const TerrainFacadePoint& c) {
    return (b.x - a.x) * (c.z - b.z) - (b.z - a.z) * (c.x - b.x);
}

bool between(float value, float a, float b) { return value >= std::min(a, b) && value <= std::max(a, b); }

bool on_segment(const TerrainFacadePoint& point, const TerrainFacadePoint& a, const TerrainFacadePoint& b) {
    return turn(a, point, b) == 0.0f && between(point.x, a.x, b.x) && between(point.z, a.z, b.z);
}

bool segments_intersect(const TerrainFacadePoint& a, const TerrainFacadePoint& b, const TerrainFacadePoint& c,
                        const TerrainFacadePoint& d) {
    const float ab_c = turn(a, b, c);
    const float ab_d = turn(a, b, d);
    const float cd_a = turn(c, d, a);
    const float cd_b = turn(c, d, b);
    if (((ab_c > 0.0f && ab_d < 0.0f) || (ab_c < 0.0f && ab_d > 0.0f)) &&
        ((cd_a > 0.0f && cd_b < 0.0f) || (cd_a < 0.0f && cd_b > 0.0f))) {
        return true;
    }
    return (ab_c == 0.0f && on_segment(c, a, b)) || (ab_d == 0.0f && on_segment(d, a, b)) ||
           (cd_a == 0.0f && on_segment(a, c, d)) || (cd_b == 0.0f && on_segment(b, c, d));
}

bool validate_support(TerrainSupport& support, const fs::path& path, int line, bool room_bounded, std::string& error) {
    if (support.name.empty() || !std::isfinite(support.level) || support.wall_metatile < 0 ||
        support.wall_metatile > 0xFF || support.outline.size() < 3) {
        error = path.string() + ':' + std::to_string(line) +
                ": support needs a name, finite level, wall metatile, and at least three x/z points";
        return false;
    }
    for (const TerrainFacadePoint& point : support.outline) {
        if (!std::isfinite(point.x) || !std::isfinite(point.z) || point.x < 0.0f || point.z < 0.0f ||
            (room_bounded && (point.x > static_cast<float>(kRoomW) || point.z > static_cast<float>(kRoomH)))) {
            error = path.string() + ':' + std::to_string(line) + ": support coordinates must be finite, non-negative" +
                    (room_bounded ? ", and inside the room bounds" : "");
            return false;
        }
    }
    const std::size_t count = support.outline.size();
    for (std::size_t i = 0; i < count; ++i) {
        const TerrainFacadePoint& current = support.outline[i];
        const TerrainFacadePoint& next    = support.outline[(i + 1) % count];
        if (current.x == next.x && current.z == next.z) {
            error = path.string() + ':' + std::to_string(line) + ": support outline has a duplicate point";
            return false;
        }
        for (std::size_t j = i + 1; j < count; ++j) {
            if (j == i + 1 || (i == 0 && j + 1 == count)) continue;
            if (segments_intersect(current, next, support.outline[j], support.outline[(j + 1) % count])) {
                error = path.string() + ':' + std::to_string(line) + ": support outline intersects itself";
                return false;
            }
        }
    }
    const float area = terrain_polygon_signed_twice_area(support.outline);
    if (std::abs(area) <= kTerrainGeometryEpsilon) {
        error = path.string() + ':' + std::to_string(line) + ": support outline has no tessellatable area";
        return false;
    }
    if (area > 0.0f) {
        error = path.string() + ':' + std::to_string(line) +
                ": support outline must be authored clockwise so edge indices remain stable";
        return false;
    }
    return true;
}

bool parse_edge_list(std::string_view text, std::vector<int>& edges) {
    if (text == "-") return true;
    while (!text.empty()) {
        const std::size_t comma      = text.find(',');
        const std::string_view token = text.substr(0, comma);
        int edge                     = -1;
        if (!parse_int(token, 10, edge)) return false;
        edges.push_back(edge);
        if (comma == std::string_view::npos) break;
        text.remove_prefix(comma + 1);
    }
    return true;
}

bool parse_support(std::istringstream& fields, TerrainLayout& out, const fs::path& path, int line, bool room_bounded,
                   std::string& error) {
    TerrainSupport support;
    std::string level;
    std::string wall;
    if (!(fields >> support.name >> level >> wall) || !level.starts_with("level=") || !wall.starts_with("wall=$") ||
        !parse_float(std::string_view(level).substr(6), support.level) ||
        !parse_int(std::string_view(wall).substr(6), 16, support.wall_metatile)) {
        error = path.string() + ':' + std::to_string(line) +
                ": support needs name level=N wall=$NN then a clockwise closed outline";
        return false;
    }
    std::vector<std::string> coordinates;
    for (std::string coordinate; fields >> coordinate;) coordinates.push_back(std::move(coordinate));
    while (!coordinates.empty() && coordinates.front().contains('=')) {
        const std::string_view option = coordinates.front();
        if (option.starts_with("projection=")) {
            const std::string_view projection = option.substr(11);
            if (projection == "source") {
                support.source_projected = true;
            } else if (projection != "world") {
                error = path.string() + ':' + std::to_string(line) + ": support projection must be source or world";
                return false;
            }
        } else if (option == "closure=facades") {
            support.close_unfacaded_edges = false;
        } else if (option != "closure=skirts") {
            error =
                path.string() + ':' + std::to_string(line) + ": unknown support option '" + std::string(option) + "'";
            return false;
        }
        coordinates.erase(coordinates.begin());
    }
    if (coordinates.size() < 6 || coordinates.size() % 2 != 0) {
        error = path.string() + ':' + std::to_string(line) +
                ": support needs optional projection=source|world and closure=skirts|facades then at least three "
                "x/z pairs";
        return false;
    }
    support.outline.resize(coordinates.size() / 2);
    for (std::size_t i = 0; i < support.outline.size(); ++i) {
        if (!parse_float(coordinates[i * 2], support.outline[i].x) ||
            !parse_float(coordinates[i * 2 + 1], support.outline[i].z)) {
            error = path.string() + ':' + std::to_string(line) + ": invalid support coordinate";
            return false;
        }
    }
    if (out.support(support.name) != nullptr) {
        error = path.string() + ':' + std::to_string(line) + ": duplicate support name '" + support.name + "'";
        return false;
    }
    if (!validate_support(support, path, line, room_bounded, error)) return false;
    TerrainLayoutParserAccess::add_support(out, std::move(support));
    return true;
}

bool parse_backdrop(std::istringstream& fields, TerrainLayout& out, const fs::path& path, int line,
                    std::string& error) {
    TerrainBackdrop backdrop;
    std::string z;
    std::string bottom;
    std::string top;
    std::string extra;
    if (!(fields >> z >> bottom >> top) || (fields >> extra) || !z.starts_with("z=") ||
        !bottom.starts_with("bottom=") || !top.starts_with("top=") ||
        !parse_float(std::string_view(z).substr(2), backdrop.z) ||
        !parse_float(std::string_view(bottom).substr(7), backdrop.bottom) ||
        !parse_float(std::string_view(top).substr(4), backdrop.top) || backdrop.top <= backdrop.bottom) {
        error = path.string() + ':' + std::to_string(line) + ": backdrop needs z=N bottom=N top=N";
        return false;
    }
    if (out.backdrop()) {
        error = path.string() + ':' + std::to_string(line) + ": only one backdrop may own a room";
        return false;
    }
    TerrainLayoutParserAccess::set_backdrop(out, backdrop);
    return true;
}

bool parse_support_closure(std::istringstream& fields, TerrainLayout& out, std::set<std::string>& overridden,
                           const fs::path& path, int line, std::string& error) {
    std::string name;
    std::string mode;
    std::string extra;
    if (!(fields >> name >> mode) || (fields >> extra) || (mode != "skirts" && mode != "facades")) {
        error =
            path.string() + ':' + std::to_string(line) + ": support-closure needs a support name and skirts or facades";
        return false;
    }
    if (!overridden.insert(name).second) {
        error = path.string() + ':' + std::to_string(line) + ": duplicate support-closure for '" + name + "'";
        return false;
    }
    if (!TerrainLayoutParserAccess::set_support_closure(out, name, mode == "skirts")) {
        error =
            path.string() + ':' + std::to_string(line) + ": support-closure names undeclared support '" + name + "'";
        return false;
    }
    return true;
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

bool parse_facade_support(std::istringstream& fields, TerrainLayout& out, const fs::path& path, int line,
                          std::string& error) {
    TerrainFacade facade;
    std::string support_field;
    std::string path_field;
    std::string floor;
    if (!(fields >> facade.source_x >> facade.source_y >> facade.source_cols >> facade.source_rows >> facade.bottom >>
          support_field >> path_field >> floor) ||
        !support_field.starts_with("support=") || !parse_facade_floor(floor, facade, path, line, error)) {
        if (error.empty()) {
            error = path.string() + ':' + std::to_string(line) +
                    ": facade-support needs sx sy cols rows bottom support=NAME edge=N|vertices=N,... floor=$NN";
        }
        return false;
    }
    std::string extra;
    if (fields >> extra) {
        error = path.string() + ':' + std::to_string(line) + ": facade-support has unexpected field '" + extra + "'";
        return false;
    }
    facade.support_name           = support_field.substr(8);
    const TerrainSupport* support = out.support(facade.support_name);
    if (support == nullptr) {
        error = path.string() + ':' + std::to_string(line) + ": facade-support names undeclared support '" +
                facade.support_name + "'; declare supports before their facade arcs";
        return false;
    }
    const int edge_count = static_cast<int>(support->outline.size());
    if (path_field.starts_with("edge=")) {
        if (!parse_int(std::string_view(path_field).substr(5), 10, facade.support_first_edge)) {
            error = path.string() + ':' + std::to_string(line) + ": invalid facade-support edge";
            return false;
        }
        if (facade.support_first_edge < 0 || facade.support_first_edge >= edge_count) {
            error = path.string() + ':' + std::to_string(line) + ": facade-support edge is outside the support outline";
            return false;
        }
        for (int point = 0; point <= facade.source_cols; ++point) {
            facade.support_vertices.push_back((facade.support_first_edge + point) % edge_count);
        }
    } else if (path_field.starts_with("vertices=")) {
        if (!parse_edge_list(std::string_view(path_field).substr(9), facade.support_vertices) ||
            facade.support_vertices.size() != static_cast<std::size_t>(facade.source_cols + 1)) {
            error = path.string() + ':' + std::to_string(line) +
                    ": facade-support vertices needs one support vertex per source-column boundary";
            return false;
        }
        facade.support_first_edge = facade.support_vertices.front();
    } else {
        error = path.string() + ':' + std::to_string(line) + ": facade-support path must be edge=N or vertices=N,...";
        return false;
    }
    if (std::ranges::any_of(facade.support_vertices,
                            [edge_count](int vertex) { return vertex < 0 || vertex >= edge_count; })) {
        error = path.string() + ':' + std::to_string(line) + ": facade-support vertex is outside the support outline";
        return false;
    }
    int traversed_edges = 0;
    for (std::size_t point = 1; point < facade.support_vertices.size(); ++point) {
        const int start = facade.support_vertices[point - 1];
        const int end   = facade.support_vertices[point];
        const int step  = (end - start + edge_count) % edge_count;
        if (step == 0) {
            error = path.string() + ':' + std::to_string(line) + ": facade-support path repeats a support vertex";
            return false;
        }
        for (int skipped = 1; skipped < step; ++skipped) {
            const TerrainFacadePoint& intermediate =
                support->outline[static_cast<std::size_t>((start + skipped) % edge_count)];
            if (!on_segment(intermediate, support->outline[static_cast<std::size_t>(start)],
                            support->outline[static_cast<std::size_t>(end)])) {
                error = path.string() + ':' + std::to_string(line) +
                        ": facade-support may skip only collinear support vertices";
                return false;
            }
        }
        traversed_edges += step;
    }
    if (traversed_edges > edge_count) {
        error = path.string() + ':' + std::to_string(line) +
                ": facade-support cannot wrap around its support outline more than once";
        return false;
    }
    facade.top = support->level;
    facade.path.reserve(static_cast<std::size_t>(facade.source_cols + 1));
    for (const int vertex : facade.support_vertices) {
        facade.path.push_back(support->world_point(support->outline[static_cast<std::size_t>(vertex)]));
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
    std::set<std::string> overridden_closures;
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
        } else if (kind == "backdrop") {
            if (!parse_backdrop(fields, out, path, line, error)) return false;
        } else if (kind == "support-closure") {
            if (!parse_support_closure(fields, out, overridden_closures, path, line, error)) return false;
        } else if (kind == "support") {
            error = path.string() + ':' + std::to_string(line) +
                    ": room files cannot own support topology; put map-space supports in MM-map.terrain";
            return false;
        } else if (kind == "facade") {
            if (!parse_facade(fields, out, path, line, error)) return false;
        } else if (kind == "facade-path") {
            if (!parse_facade_path(fields, out, path, line, error)) return false;
        } else if (kind == "facade-support") {
            if (!parse_facade_support(fields, out, path, line, error)) return false;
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
    TerrainLayoutParserAccess::set_complete_levels(out);
    if (out.facades().empty()) {
        error = path.string() + ": terrain layout needs at least one facade";
        return false;
    }
    return true;
}

using RoomFacadeLayouts = std::map<std::array<int, 2>, TerrainLayout>;

bool parse_room_facade(std::istringstream& fields, RoomFacadeLayouts& rooms, const fs::path& path, int line,
                       std::string& error) {
    int room_x = -1;
    int room_y = -1;
    if (!(fields >> room_x >> room_y) || room_x < 0 || room_y < 0) {
        error = path.string() + ':' + std::to_string(line) +
                ": room-facade needs non-negative room X/Y before the facade fields";
        return false;
    }
    return parse_facade(fields, rooms[{room_x, room_y}], path, line, error);
}

bool load_map_supports(const fs::path& path, std::vector<TerrainSupport>& supports, std::vector<TerrainClimb>& climbs,
                       RoomFacadeLayouts& room_facades, std::string& error) {
    std::ifstream input(path);
    if (!input) {
        error = "cannot read map terrain " + path.string();
        return false;
    }
    TerrainLayout parsed;
    std::string line_text;
    int line = 0;
    while (std::getline(input, line_text)) {
        ++line;
        const std::string content = line_text.substr(0, line_text.find('#'));
        std::istringstream fields(content);
        std::string kind;
        if (!(fields >> kind)) continue;
        if (kind == "support") {
            if (!parse_support(fields, parsed, path, line, false, error)) return false;
        } else if (kind == "room-facade") {
            if (!parse_room_facade(fields, room_facades, path, line, error)) return false;
        } else if (kind == "climb") {
            // Map-space climbs use map-global cell coordinates; add_views translates them into
            // every room view they touch.
            if (!parse_climb(fields, parsed, path, line, error)) return false;
        } else {
            error = path.string() + ':' + std::to_string(line) +
                    ": map terrain accepts only map-space support, room-facade, and climb directives";
            return false;
        }
    }
    supports.assign(parsed.supports().begin(), parsed.supports().end());
    climbs.assign(parsed.climbs().begin(), parsed.climbs().end());
    if (supports.empty() && climbs.empty() && room_facades.empty()) {
        error = path.string() + ": map terrain needs at least one support, room-facade, or climb";
        return false;
    }
    return true;
}

} // namespace

bool TerrainFacade::owns_source_cell(int x, int y) const {
    return x >= source_x && x < source_x + source_cols && y >= source_y && y < source_y + source_rows;
}

bool TerrainSupport::contains(float x, float z) const {
    if (outline.size() < 3) return false;
    const TerrainFacadePoint point{x, z};
    bool inside = false;
    for (std::size_t i = 0, previous = outline.size() - 1; i < outline.size(); previous = i++) {
        const TerrainFacadePoint& a = outline[previous];
        const TerrainFacadePoint& b = outline[i];
        if (on_segment(point, a, b)) return true;
        const bool crosses = (a.z > z) != (b.z > z);
        if (crosses && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x) inside = !inside;
    }
    return inside;
}

bool TerrainSupport::contains_world(float x, float z) const { return contains(x, source_projected ? z - level : z); }

TerrainFacadePoint TerrainSupport::world_point(TerrainFacadePoint source) const {
    if (source_projected) source.z += level;
    return source;
}

float TerrainSupport::area() const { return std::abs(terrain_polygon_signed_twice_area(outline)) * 0.5f; }

bool TerrainSupport::edge_is_open(int edge) const { return std::ranges::binary_search(open_edges, edge); }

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
        if (!parse_map_filename(path, map)) continue;
        std::vector<TerrainSupport> supports;
        std::vector<TerrainClimb> climbs;
        RoomFacadeLayouts room_facades;
        if (!load_map_supports(path, supports, climbs, room_facades, error) ||
            !TerrainMapTopology::add_views(loaded, map, supports, climbs, path, error)) {
            return false;
        }
        for (const auto& [room, facade_layout] : room_facades) {
            TerrainLayout& view = loaded[{map, room[0], room[1]}];
            view.map            = map;
            view.room_x         = room[0];
            view.room_y         = room[1];
            view.path           = path;
            for (const TerrainFacade& facade : facade_layout.facades()) view.add_facade(facade);
        }
    }
    for (const fs::path& path : overlay_paths) {
        std::array<int, 3> key{};
        int map = -1;
        if (parse_map_filename(path, map)) continue;
        if (!parse_filename(path, key)) {
            error = "terrain layout filename must be MM-map.terrain or MM-XX-YY.terrain: " + path.filename().string();
            return false;
        }
        TerrainLayout layout;
        if (auto existing = loaded.find(key); existing != loaded.end()) layout = std::move(existing->second);
        if (!load_layout(path, key, layout, error)) return false;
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
