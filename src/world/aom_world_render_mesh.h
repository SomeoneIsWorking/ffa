// GPU-ready flat-shaded view of exact imported AoM visual triangles.
#pragma once

#include <array>
#include <cstdint>

#include "world/aom_world_geometry.h"
#include "world/diorama_mesh.h"

namespace ffa::world {

struct AomSurfacePalette {
    std::array<float, 3> floor;
    std::array<float, 3> wall;
};

struct AomWorldRenderMesh {
    RoomMesh mesh;
    std::uint32_t rooms            = 0;
    std::uint32_t source_triangles = 0;
};

// Retains source triangle positions exactly. The palette is injected because FFA-derived material
// projection belongs to the presentation package; geometry must not invent a permanent colour rule.
AomWorldRenderMesh build_aom_world_render_mesh(const AomWorldGeometry& world, std::uint16_t center_room_x,
                                               std::uint16_t center_room_y, int radius,
                                               const AomSurfacePalette& palette);

} // namespace ffa::world
