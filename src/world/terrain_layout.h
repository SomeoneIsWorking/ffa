// Authored mapping from the guest's 2D room coordinates into the enhanced world's 3D terrain.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <map>
#include <optional>
#include <string>
#include <vector>

#include "world/rom_data.h"

namespace ffa::world {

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

struct TerrainFacade {
    int source_x       = 0;
    int source_y       = 0;
    int source_cols    = 0;
    int source_rows    = 0;
    float bottom       = 0.0f;
    float top          = 0.0f;
    int floor_metatile = -1;
    std::vector<TerrainFacadePoint> path;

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

    const std::vector<TerrainFacade>& facades() const { return facades_; }
    const std::vector<TerrainClimb>& climbs() const { return climbs_; }

  private:
    friend class TerrainLayoutParserAccess;

    void set_cell_level(int x, int y, float level);
    void add_facade(TerrainFacade facade);
    void add_climb(TerrainClimb climb);

    std::array<std::optional<float>, kRoomW * kRoomH> levels_{};
    std::vector<TerrainFacade> facades_;
    std::vector<TerrainClimb> climbs_;
};

class TerrainLayoutLibrary {
  public:
    bool load(const std::filesystem::path& directory, std::string& error);
    const TerrainLayout* find(int map, int room_x, int room_y) const;
    int layout_count() const { return static_cast<int>(layouts_.size()); }

  private:
    std::map<std::array<int, 3>, TerrainLayout> layouts_;
};

} // namespace ffa::world
