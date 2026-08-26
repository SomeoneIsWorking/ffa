// Validated mapping from the guest's 2D room coordinates into the enhanced world's 3D terrain.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <limits>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "world/rom_data.h"

namespace ffa::world {

inline constexpr float kTerrainGeometryEpsilon = std::numeric_limits<float>::epsilon() * 64.0f;

class TerrainLayoutParserAccess;

struct TerrainPoint {
    float x       = 0.0f;
    float y       = 0.0f;
    float z       = 0.0f;
    bool climbing = false;
};

struct TerrainFacadePoint {
    float x = 0.0f;
    float z = 0.0f;
};

struct TerrainSupport {
    std::string name;
    float level       = 0.0f;
    int wall_metatile = -1;
    // FFA draws elevated horizontal ground in an orthographic source picture. For those supports,
    // source Z is the FFA art/guest coordinate and world Z is source Z + level. Offline reference
    // tools may compare in that frame, but only committed FFA topology reaches this runtime type.
    bool source_projected = false;
    // Generic supports close every otherwise-unowned edge down to the adjacent level. A ledge
    // embedded in an explicitly authored backdrop instead names closure=facades: only its authored
    // TerrainFacade arcs form visible walls, so it cannot become a freestanding pillar.
    bool close_unfacaded_edges = true;
    // Closed implicitly: the last point connects back to the first. The parser stores clockwise
    // winding in the world X/Z plane so the cap normal is +Y and facade arcs face outwards.
    std::vector<TerrainFacadePoint> outline;
    // Derived when one map-space support is clipped into room-sized render views. An edge is open
    // only when the same polygon continues across that room boundary; terrain files never author
    // this list directly.
    std::vector<int> open_edges;

    bool contains(float x, float z) const;
    bool contains_world(float x, float z) const;
    TerrainFacadePoint world_point(TerrainFacadePoint source) const;
    float area() const;
    bool edge_is_open(int edge) const;
};

struct TerrainBackdrop {
    float z      = 0.0f;
    float bottom = 0.0f;
    float top    = 0.0f;
};

struct TerrainFacade {
    int source_x       = 0;
    int source_y       = 0;
    int source_cols    = 0;
    int source_rows    = 0;
    float bottom       = 0.0f;
    float top          = 0.0f;
    int floor_metatile = -1;
    std::vector<TerrainFacadePoint> path;
    std::string support_name;
    int support_first_edge = -1;
    std::vector<int> support_vertices;

    bool owns_source_cell(int x, int y) const;
    bool has_per_column_segments() const { return path.size() == static_cast<std::size_t>(source_cols + 1); }
};

struct TerrainClimb {
    float guest_x0   = 0.0f;
    float guest_z0   = 0.0f;
    float guest_x1   = 0.0f;
    float guest_z1   = 0.0f;
    float world_x0   = 0.0f;
    float world_z0   = 0.0f;
    float world_x1   = 0.0f;
    float world_z1   = 0.0f;
    float bottom     = 0.0f;
    float top        = 0.0f;
    float half_width = 0.0f;
};

class TerrainLayout {
  public:
    int map    = 0;
    int room_x = 0;
    int room_y = 0;
    std::filesystem::path path;

    std::optional<float> cell_level(int x, int y) const;
    std::optional<TerrainPoint> project_climb(float guest_x, float guest_z) const;
    const TerrainFacade* facade_at_source_cell(int x, int y) const;
    const TerrainSupport* support(std::string_view name) const;
    std::optional<float> support_height_at(float x, float z) const;
    std::optional<TerrainPoint> project_support(float guest_x, float guest_z) const;

    const std::vector<TerrainFacade>& facades() const { return facades_; }
    const std::vector<TerrainClimb>& climbs() const { return climbs_; }
    const std::vector<TerrainSupport>& supports() const { return supports_; }
    const std::optional<TerrainBackdrop>& backdrop() const { return backdrop_; }
    bool owns_all_cell_levels() const { return owns_all_cell_levels_; }

  private:
    friend class TerrainLayoutParserAccess;
    friend class TerrainLayoutLibrary;
    friend class TerrainMapTopology;

    void set_cell_level(int x, int y, float level);
    void clear_cell_level(int x, int y);
    void add_facade(TerrainFacade facade);
    void add_climb(TerrainClimb climb);
    void add_support(TerrainSupport support);
    void set_backdrop(TerrainBackdrop backdrop);
    bool set_support_closure(std::string_view name, bool close_unfacaded_edges);

    std::array<std::optional<float>, kRoomW * kRoomH> levels_{};
    bool owns_all_cell_levels_ = false;
    std::vector<TerrainFacade> facades_;
    std::vector<TerrainClimb> climbs_;
    std::vector<TerrainSupport> supports_;
    std::optional<TerrainBackdrop> backdrop_;
};

class TerrainLayoutLibrary {
  public:
    bool load(const std::filesystem::path& directory, std::string& error);
    // Map-space support topology may be generated into a private cache while committed room files
    // continue to own FFA source-art and traversal overlays. Keeping these roots separate prevents
    // a generated map file from shadowing the hand-authored room semantics.
    bool load(const std::filesystem::path& topology_directory, const std::filesystem::path& overlay_directory,
              std::string& error);
    const TerrainLayout* find(int map, int room_x, int room_y) const;
    int layout_count() const { return static_cast<int>(layouts_.size()); }

  private:
    std::map<std::array<int, 3>, TerrainLayout> layouts_;
};

} // namespace ffa::world
