// Global plateau ordering and source-footprint cliff surfaces for the connected overworld.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <vector>

#include "world/cliff_height_calibration.h"
#include "world/rom_data.h"

namespace ffa::world {

struct CliffSurfaceCell {
    // North-west, north-east, south-west, south-east.
    std::array<float, 4> heights{};
    bool cliff = false;
    // FFA's outdoor picture is an orthographic elevation projection. Horizontal source ground at
    // height Y therefore lives at world Z = source Z + Y; applying the same transform to a cliff
    // profile turns its long source-picture ribbon back into a steep face instead of a walkable
    // ramp. Kept on the surface so rendering and actor projection consume one transform.
    bool source_projected = false;
    // East and south own each shared source-grid seam exactly once. When neighboring profiles
    // disagree at that edge, these heights close the projected mesh with a textured rock return;
    // room-edge cells retain the global neighbor values, so streaming cannot reopen the seam.
    std::array<float, 2> east_neighbor_heights{};
    std::array<float, 2> south_neighbor_heights{};
    bool close_east  = false;
    bool close_south = false;
};

struct CliffRelation {
    int upper          = -1;
    int lower          = -1;
    int pictured_depth = 0;
};

struct CliffEmbeddingStats {
    int horizontal_components = 0;
    int ordering_relations    = 0;
    int metric_conflicts      = 0;
    int profiled_cliff_cells  = 0;
    int source_cliff_cells    = 0;
    int projected_seams       = 0;
    int max_level             = 0;
    int calibrated_components = 0;
    float max_height          = 0.0f;
};

// Minimal integer embedding of a directed upper->lower partial order. Pictured depths are retained
// for diagnostics but do not enter the solution. A cycle or a base constrained above another node
// is rejected rather than hidden behind a shortest-path choice.
bool solve_plateau_levels(int component_count, int base, std::span<const CliffRelation> relations,
                          std::vector<int>& levels, std::string& error);

class CliffEmbedding {
  public:
    // `transitions` is row-major: zero is horizontal source art, one is cliff/vine art, and two is
    // an explicit source slope. Pictured transition depth establishes ordering only; it is never
    // accumulated as geographic height.
    bool build(std::span<const std::uint8_t> transitions, int width, int height, std::string& error);
    bool build(std::span<const std::uint8_t> transitions, int width, int height,
               std::span<const PlateauHeightAnchor> calibrations, std::string& error);

    const CliffSurfaceCell* surface_at(int x, int z) const;
    int width() const { return width_; }
    int height() const { return height_; }
    int base_component() const { return base_component_; }
    std::span<const int> levels() const { return levels_; }
    std::span<const float> heights() const { return heights_; }
    std::span<const CliffRelation> relations() const { return relations_; }
    const CliffEmbeddingStats& stats() const { return stats_; }
    bool valid() const { return !surfaces_.empty(); }

  private:
    int width_          = 0;
    int height_         = 0;
    int base_component_ = -1;
    std::vector<CliffSurfaceCell> surfaces_;
    std::vector<int> levels_;
    std::vector<float> heights_;
    std::vector<CliffRelation> relations_;
    CliffEmbeddingStats stats_{};
};

// The ROM supplies one immutable connected embedding for map $00. Other maps remain on their
// source plane until their own ordering graph is evidenced; a failed map-$00 build refuses load.
class CliffEmbeddingLibrary {
  public:
    bool build(const RomData& rom, std::string& error);
    bool build(const RomData& rom, const std::filesystem::path& calibration_path, std::string& error);
    const CliffEmbedding* find(int map) const;

  private:
    std::array<CliffEmbedding, kMapCount> maps_{};
};

float cliff_surface_height_at(const CliffSurfaceCell& surface, float local_x, float local_z);
float cliff_surface_world_z_at(const CliffSurfaceCell& surface, float source_z, float local_x, float local_z);
bool cliff_surface_is_sloped(const CliffSurfaceCell& surface);

} // namespace ffa::world
