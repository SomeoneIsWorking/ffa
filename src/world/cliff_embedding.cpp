#include "world/cliff_embedding.h"

#include <algorithm>
#include <cmath>
#include <deque>
#include <functional>
#include <limits>
#include <map>
#include <set>
#include <utility>

#include "lucent/log.h"
#include "world/outdoor_terrain.h"

namespace ffa::world {
namespace {

struct Cell {
    int x = 0;
    int z = 0;
};

struct DirectRun {
    int upper   = -1;
    int lower   = -1;
    int x       = 0;
    int start_z = 0;
    int end_z   = 0;
};

std::size_t index_of(int x, int z, int width) { return static_cast<std::size_t>(z * width + x); }

bool in_bounds(int x, int z, int width, int height) { return x >= 0 && x < width && z >= 0 && z < height; }

bool label_horizontal_components(std::span<const std::uint8_t> transitions, int width, int height,
                                 std::vector<int>& labels, std::vector<std::vector<Cell>>& components,
                                 std::string& error) {
    labels.assign(static_cast<std::size_t>(width * height), -1);
    for (int z = 0; z < height; ++z) {
        for (int x = 0; x < width; ++x) {
            const std::size_t start = index_of(x, z, width);
            if (transitions[start] != 0 || labels[start] >= 0) continue;
            const int component = static_cast<int>(components.size());
            components.push_back({{x, z}});
            labels[start] = component;
            std::deque<Cell> pending{{x, z}};
            while (!pending.empty()) {
                const Cell cell = pending.front();
                pending.pop_front();
                for (const Cell neighbor : {Cell{cell.x - 1, cell.z}, Cell{cell.x + 1, cell.z},
                                            Cell{cell.x, cell.z - 1}, Cell{cell.x, cell.z + 1}}) {
                    if (!in_bounds(neighbor.x, neighbor.z, width, height)) continue;
                    const std::size_t at = index_of(neighbor.x, neighbor.z, width);
                    if (transitions[at] != 0 || labels[at] >= 0) continue;
                    labels[at] = component;
                    components.back().push_back(neighbor);
                    pending.push_back(neighbor);
                }
            }
        }
    }
    if (!components.empty()) return true;
    error = "connected cliff embedding contains no horizontal source component";
    return false;
}

int select_boundary_base(const std::vector<std::vector<Cell>>& components, int width, int height) {
    int base            = -1;
    std::size_t largest = 0;
    for (int component = 0; component < static_cast<int>(components.size()); ++component) {
        const auto& cells           = components[static_cast<std::size_t>(component)];
        const bool reaches_boundary = std::ranges::any_of(cells, [&](const Cell& cell) {
            return cell.x == 0 || cell.z == 0 || cell.x == width - 1 || cell.z == height - 1;
        });
        if (reaches_boundary && cells.size() > largest) {
            largest = cells.size();
            base    = component;
        }
    }
    return base;
}

std::map<std::pair<int, int>, int> find_ordering_relations(std::span<const std::uint8_t> transitions,
                                                           const std::vector<int>& labels,
                                                           const std::vector<std::vector<Cell>>& components, int base,
                                                           int width, int height) {
    std::map<std::pair<int, int>, int> relations;
    for (int upper = 0; upper < static_cast<int>(components.size()); ++upper) {
        if (upper == base) continue;
        std::set<std::pair<int, int>> seeds;
        for (const Cell cell : components[static_cast<std::size_t>(upper)]) {
            for (int dx = -1; dx <= 1; ++dx) {
                const int x = cell.x + dx;
                const int z = cell.z + 1;
                if (in_bounds(x, z, width, height) && transitions[index_of(x, z, width)] != 0) { seeds.emplace(x, z); }
            }
        }
        for (const auto [x, start_z] : seeds) {
            int end_z = start_z;
            while (end_z < height && transitions[index_of(x, end_z, width)] != 0) ++end_z;
            if (end_z >= height) continue;
            const int lower = labels[index_of(x, end_z, width)];
            if (lower < 0 || lower == upper) continue;
            const int depth  = end_z - start_z;
            const auto key   = std::pair{upper, lower};
            const auto found = relations.find(key);
            if (found == relations.end() || depth < found->second) relations[key] = depth;
        }
    }
    return relations;
}

bool solve_plateau_levels_impl(int component_count, int base, std::span<const CliffRelation> relations,
                               std::vector<int>& levels, std::string& error) {
    std::vector<std::vector<int>> lower(static_cast<std::size_t>(component_count));
    for (const CliffRelation& relation : relations) {
        if (relation.upper < 0 || relation.upper >= component_count || relation.lower < 0 ||
            relation.lower >= component_count || relation.upper == relation.lower) {
            error = "connected cliff ordering contains an invalid component relation";
            return false;
        }
        lower[static_cast<std::size_t>(relation.upper)].push_back(relation.lower);
    }
    std::vector<std::uint8_t> state(static_cast<std::size_t>(component_count));
    std::vector<std::uint8_t> reaches_base(static_cast<std::size_t>(component_count));
    levels.assign(static_cast<std::size_t>(component_count), 0);
    std::function<bool(int)> visit = [&](int component) {
        std::uint8_t& mark = state[static_cast<std::size_t>(component)];
        if (mark == 1) {
            error = "connected cliff ordering contains a directed cycle at component " + std::to_string(component);
            return false;
        }
        if (mark == 2) return true;
        mark              = 1;
        int level         = component == base ? 0 : 1;
        bool reaches_root = component == base;
        for (const int next : lower[static_cast<std::size_t>(component)]) {
            if (!visit(next)) return false;
            level        = std::max(level, levels[static_cast<std::size_t>(next)] + 1);
            reaches_root = reaches_root || reaches_base[static_cast<std::size_t>(next)] != 0;
        }
        if (!reaches_root) {
            error = "connected cliff component " + std::to_string(component) +
                    " has no descending ordering path to the base";
            return false;
        }
        levels[static_cast<std::size_t>(component)]       = level;
        reaches_base[static_cast<std::size_t>(component)] = 1;
        mark                                              = 2;
        return true;
    };
    for (int component = 0; component < component_count; ++component) {
        if (!visit(component)) return false;
    }
    if (levels[static_cast<std::size_t>(base)] != 0) {
        error = "connected cliff base component is constrained above another plateau";
        return false;
    }
    return true;
}

std::vector<DirectRun> find_direct_runs(std::span<const std::uint8_t> transitions, const std::vector<int>& labels,
                                        const std::vector<std::vector<Cell>>& components, int base, int width,
                                        int height) {
    std::map<std::pair<int, int>, DirectRun> unique;
    for (int upper = 0; upper < static_cast<int>(components.size()); ++upper) {
        if (upper == base) continue;
        for (const Cell cell : components[static_cast<std::size_t>(upper)]) {
            const int start_z = cell.z + 1;
            if (start_z >= height || transitions[index_of(cell.x, start_z, width)] == 0) continue;
            int end_z = start_z;
            while (end_z < height && transitions[index_of(cell.x, end_z, width)] != 0) ++end_z;
            if (end_z >= height) continue;
            const int lower = labels[index_of(cell.x, end_z, width)];
            if (lower < 0 || lower == upper) continue;
            unique.emplace(std::pair{cell.x, start_z}, DirectRun{upper, lower, cell.x, start_z, end_z});
        }
    }
    std::vector<DirectRun> runs;
    runs.reserve(unique.size());
    for (const auto& [key, run] : unique) {
        static_cast<void>(key);
        runs.push_back(run);
    }
    return runs;
}

std::vector<float> transition_component_floors(std::span<const std::uint8_t> transitions,
                                               const std::vector<int>& labels, std::span<const float> heights,
                                               int width, int height) {
    std::vector<float> result(static_cast<std::size_t>(width * height), 0.0f);
    std::vector<std::uint8_t> visited(result.size());
    for (int start_z = 0; start_z < height; ++start_z) {
        for (int start_x = 0; start_x < width; ++start_x) {
            const std::size_t start = index_of(start_x, start_z, width);
            if (transitions[start] == 0 || visited[start] != 0) continue;
            std::deque<Cell> pending{{start_x, start_z}};
            std::vector<Cell> cells;
            float floor    = std::numeric_limits<float>::max();
            visited[start] = 1;
            while (!pending.empty()) {
                const Cell cell = pending.front();
                pending.pop_front();
                cells.push_back(cell);
                for (const Cell neighbor : {Cell{cell.x - 1, cell.z}, Cell{cell.x + 1, cell.z},
                                            Cell{cell.x, cell.z - 1}, Cell{cell.x, cell.z + 1}}) {
                    if (!in_bounds(neighbor.x, neighbor.z, width, height)) continue;
                    const std::size_t at = index_of(neighbor.x, neighbor.z, width);
                    if (transitions[at] == 0) {
                        const int component = labels[at];
                        if (component >= 0) floor = std::min(floor, heights[static_cast<std::size_t>(component)]);
                    } else if (visited[at] == 0) {
                        visited[at] = 1;
                        pending.push_back(neighbor);
                    }
                }
            }
            if (floor == std::numeric_limits<float>::max()) floor = 0.0f;
            for (const Cell cell : cells) result[index_of(cell.x, cell.z, width)] = floor;
        }
    }
    return result;
}

bool resolve_component_heights(std::span<const PlateauHeightAnchor> calibrations,
                               std::span<const std::uint8_t> transitions, const std::vector<int>& labels, int width,
                               int height, int base, std::span<const int> ordinal_levels,
                               std::span<const CliffRelation> relations, std::vector<float>& heights,
                               std::string& error) {
    heights.assign(ordinal_levels.begin(), ordinal_levels.end());
    if (calibrations.empty()) return true;
    std::vector<std::uint8_t> assigned(heights.size());
    assigned[static_cast<std::size_t>(base)] = 1;
    heights[static_cast<std::size_t>(base)]  = 0.0f;
    for (const PlateauHeightAnchor& anchor : calibrations) {
        if (!std::isfinite(anchor.height) || anchor.height <= 0.0f) {
            error = "plateau height calibration needs a positive finite height";
            return false;
        }
        if (!in_bounds(anchor.x, anchor.z, width, height)) {
            error = "plateau height anchor (" + std::to_string(anchor.x) + "," + std::to_string(anchor.z) +
                    ") lies outside the connected map";
            return false;
        }
        const std::size_t at = index_of(anchor.x, anchor.z, width);
        if (transitions[at] != 0 || labels[at] < 0) {
            error = "plateau height anchor (" + std::to_string(anchor.x) + "," + std::to_string(anchor.z) +
                    ") does not identify a horizontal component";
            return false;
        }
        const int component = labels[at];
        if (component == base) {
            error = "plateau height calibration must not override the world base";
            return false;
        }
        if (assigned[static_cast<std::size_t>(component)] != 0) {
            error = "plateau height calibration identifies component " + std::to_string(component) + " twice";
            return false;
        }
        heights[static_cast<std::size_t>(component)]  = anchor.height;
        assigned[static_cast<std::size_t>(component)] = 1;
    }
    const auto missing = std::ranges::find(assigned, std::uint8_t{0});
    if (missing != assigned.end()) {
        error = "plateau height calibration covers " + std::to_string(calibrations.size()) + "/" +
                std::to_string(heights.size() - 1) + " elevated components; first missing component " +
                std::to_string(std::distance(assigned.begin(), missing));
        return false;
    }
    for (const CliffRelation& relation : relations) {
        const float upper = heights[static_cast<std::size_t>(relation.upper)];
        const float lower = heights[static_cast<std::size_t>(relation.lower)];
        if (upper <= lower) {
            error = "plateau height calibration reverses upper/lower relation " + std::to_string(relation.upper) +
                    " -> " + std::to_string(relation.lower);
            return false;
        }
    }
    return true;
}

} // namespace

bool solve_plateau_levels(int component_count, int base, std::span<const CliffRelation> relations,
                          std::vector<int>& levels, std::string& error) {
    if (component_count <= 0 || base < 0 || base >= component_count) {
        error = "connected cliff ordering needs a valid component count and base";
        return false;
    }
    return solve_plateau_levels_impl(component_count, base, relations, levels, error);
}

bool CliffEmbedding::build(std::span<const std::uint8_t> transitions, int width, int height, std::string& error) {
    return build(transitions, width, height, {}, error);
}

bool CliffEmbedding::build(std::span<const std::uint8_t> transitions, int width, int height,
                           std::span<const PlateauHeightAnchor> calibrations, std::string& error) {
    *this = {};
    if (width <= 0 || height <= 0 || transitions.size() != static_cast<std::size_t>(width * height)) {
        error = "connected cliff embedding needs a non-empty rectangular transition grid";
        return false;
    }

    std::vector<int> labels;
    std::vector<std::vector<Cell>> components;
    if (!label_horizontal_components(transitions, width, height, labels, components, error)) return false;
    const int base = select_boundary_base(components, width, height);
    if (base < 0) {
        error = "connected cliff embedding has no horizontal component touching the map boundary";
        return false;
    }
    const auto relation_map = find_ordering_relations(transitions, labels, components, base, width, height);
    std::vector<CliffRelation> relation_list;
    relation_list.reserve(relation_map.size());
    for (const auto& [edge, pictured_depth] : relation_map) {
        relation_list.push_back({edge.first, edge.second, pictured_depth});
    }
    std::vector<int> levels;
    if (!solve_plateau_levels(static_cast<int>(components.size()), base, relation_list, levels, error)) return false;
    std::vector<float> component_heights;
    if (!resolve_component_heights(calibrations, transitions, labels, width, height, base, levels, relation_list,
                                   component_heights, error)) {
        return false;
    }

    width_          = width;
    height_         = height;
    base_component_ = base;
    levels_         = levels;
    heights_        = component_heights;
    surfaces_.resize(static_cast<std::size_t>(width * height));
    const std::vector<float> transition_floors =
        transition_component_floors(transitions, labels, component_heights, width, height);
    for (int z = 0; z < height; ++z) {
        for (int x = 0; x < width; ++x) {
            const std::size_t at = index_of(x, z, width);
            const float level =
                transitions[at] == 0 ? component_heights[static_cast<std::size_t>(labels[at])] : transition_floors[at];
            surfaces_[at].heights.fill(level);
            surfaces_[at].source_projected = true;
        }
    }

    const std::vector<DirectRun> runs = find_direct_runs(transitions, labels, components, base, width, height);
    for (const DirectRun& run : runs) {
        const float upper = component_heights[static_cast<std::size_t>(run.upper)];
        const float lower = component_heights[static_cast<std::size_t>(run.lower)];
        const float depth = static_cast<float>(run.end_z - run.start_z);
        for (int z = run.start_z; z < run.end_z; ++z) {
            const float north         = std::lerp(upper, lower, static_cast<float>(z - run.start_z) / depth);
            const float south         = std::lerp(upper, lower, static_cast<float>(z + 1 - run.start_z) / depth);
            CliffSurfaceCell& surface = surfaces_[index_of(run.x, z, width)];
            surface.heights           = {north, north, south, south};
            surface.cliff             = true;
        }
    }

    constexpr float kSeamEpsilon = 0.0001f;
    for (int z = 0; z < height; ++z) {
        for (int x = 0; x < width; ++x) {
            CliffSurfaceCell& surface = surfaces_[index_of(x, z, width)];
            if (x + 1 < width) {
                const CliffSurfaceCell& east  = surfaces_[index_of(x + 1, z, width)];
                surface.east_neighbor_heights = {east.heights[0], east.heights[2]};
                surface.close_east            = std::abs(surface.heights[1] - east.heights[0]) > kSeamEpsilon ||
                                                std::abs(surface.heights[3] - east.heights[2]) > kSeamEpsilon;
            }
            if (z + 1 < height) {
                const CliffSurfaceCell& south  = surfaces_[index_of(x, z + 1, width)];
                surface.south_neighbor_heights = {south.heights[0], south.heights[1]};
                surface.close_south            = std::abs(surface.heights[2] - south.heights[0]) > kSeamEpsilon ||
                                                 std::abs(surface.heights[3] - south.heights[1]) > kSeamEpsilon;
            }
        }
    }

    relations_    = std::move(relation_list);
    int conflicts = 0;
    for (const CliffRelation& relation : relations_) {
        const float assigned = component_heights[static_cast<std::size_t>(relation.upper)] -
                               component_heights[static_cast<std::size_t>(relation.lower)];
        conflicts += std::abs(assigned - static_cast<float>(relation.pictured_depth)) > 0.0001f;
    }
    stats_.horizontal_components = static_cast<int>(components.size());
    stats_.ordering_relations    = static_cast<int>(relations_.size());
    stats_.metric_conflicts      = conflicts;
    stats_.profiled_cliff_cells  = static_cast<int>(std::ranges::count_if(surfaces_, &CliffSurfaceCell::cliff));
    stats_.source_cliff_cells =
        static_cast<int>(std::ranges::count_if(transitions, [](std::uint8_t value) { return value != 0; }));
    stats_.projected_seams =
        static_cast<int>(
            std::ranges::count_if(surfaces_, [](const CliffSurfaceCell& surface) { return surface.close_east; })) +
        static_cast<int>(
            std::ranges::count_if(surfaces_, [](const CliffSurfaceCell& surface) { return surface.close_south; }));
    stats_.max_level             = *std::ranges::max_element(levels_);
    stats_.calibrated_components = static_cast<int>(calibrations.size());
    stats_.max_height            = *std::ranges::max_element(heights_);
    return true;
}

const CliffSurfaceCell* CliffEmbedding::surface_at(int x, int z) const {
    if (!in_bounds(x, z, width_, height_)) return nullptr;
    return &surfaces_[index_of(x, z, width_)];
}

bool CliffEmbeddingLibrary::build(const RomData& rom, std::string& error) { return build(rom, {}, error); }

bool CliffEmbeddingLibrary::build(const RomData& rom, const std::filesystem::path& calibration_path,
                                  std::string& error) {
    maps_                             = {};
    constexpr int kConnectedOverworld = 0;
    const MapRooms& rooms             = rom.rooms(kConnectedOverworld);
    if (!rooms.valid) {
        error = "connected overworld map $00 is absent from the decoded ROM";
        return false;
    }
    const int width  = rooms.width * kRoomW;
    const int height = rooms.height * kRoomH;
    std::vector<std::uint8_t> transitions(static_cast<std::size_t>(width * height));
    const auto metatiles = rom.metatiles(kConnectedOverworld);
    for (int room_y = 0; room_y < rooms.height; ++room_y) {
        for (int room_x = 0; room_x < rooms.width; ++room_x) {
            std::string room_error;
            const std::vector<std::uint8_t> grid = rom.room_grid(kConnectedOverworld, room_x, room_y, room_error);
            if (grid.size() != static_cast<std::size_t>(kRoomW * kRoomH)) {
                error = "connected cliff embedding failed to decode room (" + std::to_string(room_x) + "," +
                        std::to_string(room_y) + "): " + room_error;
                return false;
            }
            for (int y = 0; y < kRoomH; ++y) {
                for (int x = 0; x < kRoomW; ++x) {
                    const std::uint8_t metatile = grid[index_of(x, y, kRoomW)];
                    const TerrainClass terrain  = classify_metatile(kConnectedOverworld, metatile);
                    const bool vine = metatile < metatiles.size() && (metatiles[metatile].word() & 0x0800U) != 0;
                    const std::uint8_t kind =
                        static_cast<std::uint8_t>(is_explicit_slope_metatile(kConnectedOverworld, metatile) ? 2
                                                  : (terrain_is_cliff_face(terrain) || vine)                ? 1
                                                                                                            : 0);
                    const int world_x                              = room_x * kRoomW + x;
                    const int world_z                              = room_y * kRoomH + y;
                    transitions[index_of(world_x, world_z, width)] = kind;
                }
            }
        }
    }
    std::vector<PlateauHeightAnchor> calibrations;
    if (!calibration_path.empty() && !load_plateau_height_calibrations(calibration_path, calibrations, error)) {
        return false;
    }
    if (!maps_[kConnectedOverworld].build(transitions, width, height, calibrations, error)) return false;
    const CliffEmbeddingStats& stats = maps_[kConnectedOverworld].stats();
    lucent::info("render",
                 "connected cliff embedding map $00: {} horizontal component(s), {} ordering relation(s), "
                 "{} pictured-depth conflict(s), ordinal levels 0..{}, authored heights 0..{}, "
                 "{} calibrated plateau(s), {} of {} cliff/slope cell(s) profiled, {} projected seam closure(s)",
                 stats.horizontal_components, stats.ordering_relations, stats.metric_conflicts, stats.max_level,
                 stats.max_height, stats.calibrated_components, stats.profiled_cliff_cells, stats.source_cliff_cells,
                 stats.projected_seams);
    return true;
}

const CliffEmbedding* CliffEmbeddingLibrary::find(int map) const {
    if (map < 0 || map >= kMapCount || !maps_[static_cast<std::size_t>(map)].valid()) return nullptr;
    return &maps_[static_cast<std::size_t>(map)];
}

float cliff_surface_height_at(const CliffSurfaceCell& surface, float local_x, float local_z) {
    const float north = std::lerp(surface.heights[0], surface.heights[1], std::clamp(local_x, 0.0f, 1.0f));
    const float south = std::lerp(surface.heights[2], surface.heights[3], std::clamp(local_x, 0.0f, 1.0f));
    return std::lerp(north, south, std::clamp(local_z, 0.0f, 1.0f));
}

float cliff_surface_world_z_at(const CliffSurfaceCell& surface, float source_z, float local_x, float local_z) {
    return source_z + (surface.source_projected ? cliff_surface_height_at(surface, local_x, local_z) : 0.0f);
}

bool cliff_surface_is_sloped(const CliffSurfaceCell& surface) {
    return std::ranges::any_of(surface.heights,
                               [&](float height) { return std::abs(height - surface.heights.front()) > 0.0001f; });
}

} // namespace ffa::world
