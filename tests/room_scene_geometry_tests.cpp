// Focused checks for geometry that exists only because an exact room scene names it.

#include <algorithm>
#include <cmath>
#include <print>
#include <string>
#include <vector>

#include "world/room_scene_geometry.h"

namespace {
int g_checks   = 0;
int g_failures = 0;

void check(bool condition, std::string_view message) {
    ++g_checks;
    if (condition) return;
    ++g_failures;
    std::println("FAIL  {}", message);
}

bool near(float a, float b) { return std::abs(a - b) < 0.001f; }
} // namespace

int main() {
    using namespace ffa::world;

    int map      = 0;
    int metatile = 0;
    ShapeSpec parsed;
    std::string error;
    check(parse_shape_line("00 $09 upright depth=1 return=east return-to=0.72", 1, map, metatile, parsed, error) &&
              parsed.depth_returns == ShapeSpec::kEastEdge && near(parsed.return_depth, 0.72f),
          "an explicit east depth return and its destination parse together");
    check(!parse_shape_line("00 $09 upright return=east", 2, map, metatile, parsed, error),
          "a depth return without an authored destination is refused");
    check(!parse_shape_line("00 $09 upright return-to=-1", 3, map, metatile, parsed, error),
          "a destination without a return side is refused even when it equals the internal sentinel");

    RoomMesh mesh;
    std::vector<CellArt> art(kRoomW * kRoomH);
    for (int y = 0; y < 3; ++y) {
        for (int x = 0; x < 2; ++x) {
            CellInfo& cell          = mesh.cells[y * kRoomW + x];
            cell.object             = 7;
            cell.spec.shape         = Shape::kUpright;
            cell.spec.depth         = 1.0f;
            cell.spec.return_depth  = 0.72f;
            cell.spec.depth_returns = ShapeSpec::kEastEdge;
        }
    }
    append_manual_scene_finishes(mesh, art, 0.94f);
    check(mesh.vertices.size() == 72, "a three-cell-tall return emits exactly its twelve textured quadrants");

    const auto [min_z, max_z] = std::ranges::minmax_element(mesh.vertices, {}, &Vertex::z);
    const auto [min_y, max_y] = std::ranges::minmax_element(mesh.vertices, {}, &Vertex::y);
    check(std::ranges::all_of(mesh.vertices, [](const Vertex& vertex) { return near(vertex.x, 2.0f); }) &&
              near(min_z->z, 2.16f) && near(max_z->z, 3.0f) && near(min_y->y, 0.0f) && near(max_y->y, 3.0f),
          "the return joins only the two explicitly named depths across the full authored height");

    std::println("{} room-scene geometry check(s), {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
