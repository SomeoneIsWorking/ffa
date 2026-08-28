#pragma once

#include <array>
#include <optional>
#include <span>
#include <vector>

#include "world/diorama_mesh.h"
#include "world/terrain_layout.h"

namespace ffa::world {

// Ambient-occlusion samples at the metatile's 3x3 half-cell lattice, in row-major Z/X order.
// A cap vertex samples this grid at its exact cell-local position, so clipping the surface does not
// introduce shade seams or a second shading rule.
using TerrainShadeGrid = std::array<float, 9>;

struct TerrainSupportGeometryStats {
    int source_triangles   = 0;
    int clipped_quadrants  = 0;
    int triangles          = 0;
    int vertices           = 0;
    float projected_area   = 0.0f;
    bool complete_room_art = false;
    bool complete_shading  = false;
};

struct TerrainSupportSkirtStats {
    int edges            = 0;
    int vertices         = 0;
    int local_wall_art   = 0;
    int missing_wall_art = 0;
};

// Emits one complete metatile-sized ground picture. This is the rectangular fallback used when no
// authored support owns the cell's elevation; it shares the cap path's UV and shade implementation.
void append_cell_ground(std::vector<Vertex>& vertices, int cell_x, int cell_z, float level, const CellArt& art,
                        const TerrainShadeGrid& shading);

// Emits the same complete metatile picture over a four-corner cliff-ribbon profile. The 2x2
// subdivision preserves the original Game Boy quadrant artwork and provides stable normals across
// a non-planar slope; authored support caps use the shared 1/16-cell voxel lattice.
void append_cell_surface(std::vector<Vertex>& vertices, int cell_x, int cell_z, const CliffSurfaceCell& surface,
                         const CellArt& art, const TerrainShadeGrid& shading);

// One authoritative dispatch for callers that may have a connected cliff profile. Keeping this
// decision beside the two emitters prevents every floor fallback in the mesh composer from growing
// its own profile-vs-flat branch.
void append_profiled_cell_ground(std::vector<Vertex>& vertices, int cell_x, int cell_z, float fallback_level,
                                 const std::optional<CliffSurfaceCell>& surface, const CellArt& art,
                                 const TerrainShadeGrid& shading);

// True only when the support has positive projected area inside this room cell. Merely sharing a
// boundary does not transfer ownership. Ground rendering and walk-raster fallback use this same
// predicate so a disconnected cell at the same elevation is not accidentally suppressed.
bool terrain_support_owns_cell(const TerrainSupport& support, int cell_x, int cell_z);

// Emits one authored horizontal support at `support.level` as 1/16-cell voxel-top faces. Exact
// polygon coverage selects the boundary voxels while preserving the support's projected area.
// Every face samples the corresponding resolved room-art texel and AO position, so the shape is
// voxelized without stretching one texture over the support's bounding box.
//
// Both input spans are all-or-nothing contracts: fewer than 80 entries emits no geometry and the
// corresponding completeness flag remains false. The caller therefore cannot accidentally texture
// a valid contour with a partial or stale room picture.
TerrainSupportGeometryStats append_terrain_support_cap(std::vector<Vertex>& vertices, const TerrainSupport& support,
                                                       std::span<const CellArt> room_art,
                                                       std::span<const TerrainShadeGrid> room_shading);

// Closes every non-open support edge not already covered down to its adjacent lower support (or
// level zero) with faces on the shared voxel lattice. Explicit facade art remains authoritative; this emits only the
// missing lower span or an entirely unpainted return, repeating the support's named live wall
// metatile at its natural scale rather than fitting one picture across the whole edge.
TerrainSupportSkirtStats append_terrain_support_skirts(std::vector<Vertex>& vertices, const TerrainLayout& layout,
                                                       std::span<const std::uint8_t> room_tiles,
                                                       std::span<const CellArt> room_art, float shade);

} // namespace ffa::world
