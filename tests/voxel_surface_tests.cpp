// Tests for the hand-authored voxel surface path. These exercise the shipping mesh builder,
// not a test-only reimplementation of its painting or face-culling rules.

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <format>
#include <print>
#include <set>
#include <string>
#include <utility>
#include <vector>

#include "world/diorama_mesh.h"

namespace {
int g_checks = 0, g_failures = 0;
void check(bool condition, std::string_view description) {
    ++g_checks;
    if (!condition) {
        ++g_failures;
        std::println("FAIL  {}", description);
    }
}
} // namespace

int main() {
    // ── hand-woven models ───────────────────────────────────────────────────────────────────────
    // The geometry, which up to now had only been looked at. What a wrong emitter still LOOKS fine
    // doing: culling nothing (a solid block costs six faces per voxel instead of the surface),
    // placing a model in a cell's corner, or drawing a grouped model once per cell.
    {
        std::string error;
        int map = 0, mt = 0;
        ffa::world::ShapeSpec spec;
        check(ffa::world::parse_shape_line("03 $1d model model=stool", 1, map, mt, spec, error) &&
                  spec.shape == ffa::world::Shape::kModel && spec.model == "stool",
              "a model placement parses and carries its name");
        check(!ffa::world::parse_shape_line("03 $1d model", 2, map, mt, spec, error),
              "a model placement with no model= is REJECTED — it names nothing to draw");
        check(!ffa::world::parse_shape_line("03 $1d voxel h=1", 3, map, mt, spec, error),
              "the removed pixel-extrusion placement is REJECTED");
        check(ffa::world::parse_shape_line("03 $1d model model=x floor=$38", 4, map, mt, spec, error) &&
                  spec.floor_metatile == 0x38,
              "floor= names the metatile whose picture lies underneath");
        check(ffa::world::parse_shape_line("03 $1d flat floor=$38", 4, map, mt, spec, error) &&
                  spec.floor_metatile == 0x38,
              "an exact flat placement can replace baked decoration with live room-floor artwork");
        check(ffa::world::parse_shape_line("03 $1d model model=x paint=front top=$38", 5, map, mt, spec, error) &&
                  spec.top_metatile == 0x38,
              "top= names a facade model's upward-face artwork");
        check(!ffa::world::parse_shape_line("03 $1d model model=x top=$38", 5, map, mt, spec, error),
              "top= without facade painting is REJECTED rather than ignored");
        check(ffa::world::parse_shape_line("03 $1d model model=x offset-z=-0.5", 5, map, mt, spec, error) &&
                  spec.offset_z == -0.5f,
              "a model can explicitly offset its authored footprint");
        check(!ffa::world::parse_shape_line("03 $1d upright offset-z=-0.5", 5, map, mt, spec, error),
              "an offset on picture geometry is REJECTED rather than ignored");
        check(!ffa::world::parse_shape_line("03 $1d model model=x floor=zz", 5, map, mt, spec, error),
              "a floor= that is not a metatile index is REJECTED");
        check(ffa::world::parse_shape_line("03 $1d model model=x surface=walk", 6, map, mt, spec, error) &&
                  spec.walk_surface,
              "surface=walk explicitly marks a model as a character walk surface");
        check(!ffa::world::parse_shape_line("03 $1d flat surface=walk", 7, map, mt, spec, error),
              "surface=walk on a non-model is REJECTED rather than ignored");
        check(!ffa::world::parse_shape_line("03 $1d flat raise=1,2", 8, map, mt, spec, error),
              "raise= is REJECTED instead of silently restoring procedural extrusion");
    }

    // The mesh a model actually produces. Built through the real path — a real authored table and
    // a real library — because the interesting failures are in the wiring, not in the arithmetic.
    {
        using namespace ffa::world;
        // A 2x2x2 solid cube of one colour. Every voxel has exactly three exposed faces, so the
        // whole surface is 24 faces: a culling emitter says 24 and one that culls nothing says 48.
        VoxModel cube;
        cube.size_x = cube.size_y = cube.size_z = 2;
        cube.palette[1]                         = 0xFF808080u;
        for (int z = 0; z < 2; ++z)
            for (int y = 0; y < 2; ++y)
                for (int x = 0; x < 2; ++x)
                    cube.voxels.push_back(
                        {static_cast<std::uint8_t>(x), static_cast<std::uint8_t>(y), static_cast<std::uint8_t>(z), 1});
        cube.occupancy.assign(8, 1);
        check(cube.solid(1, 1, 1) && !cube.solid(2, 0, 0), "a model knows which of its own cells are solid");

        VoxLibrary lib;
        lib.insert("cube", cube);

        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[0]  = 0x10;             // one lone model cell
        tiles[11] = tiles[21] = 0x20; // two cells of one grouped model, stacked in z
        tiles[13]             = 0x30; // a model whose name does not resolve
        std::vector<Metatile> mts(0x40);
        std::vector<CellArt> art(kRoomW * kRoomH);

        std::string error;
        ShapeTable table;
        // paint=own: these check the model's own vertex stream and its geometry. The DEFAULT is
        // paint=tile, which paints from the game's pixels and emits into the terrain stream
        // instead; that path is checked separately below.
        check(table.load_text("03 $00 flat\n"
                              "03 $10 model model=cube paint=own surface=walk\n"
                              "03 $20 model model=cube group=thing paint=own\n"
                              "03 $30 model model=missing paint=own\n",
                              "<test>", error),
              "a placement table parses from text");

        const RoomMesh mesh = build_room_mesh(tiles, mts, art, &table, 3, {}, 0.0f, &lib);
        check(mesh.model_drawn == 2, "the lone model and the GROUPED pair are two objects, not three");
        check(mesh.model_requests == 3, "and the unresolved one is still counted as asked for");
        check(mesh.model_faces == 48, "each cube is its 24-face surface, not its 48 raw faces");
        check(mesh.model_vertices.size() == static_cast<std::size_t>(mesh.model_faces) * 6,
              "every face is two triangles");

        // Centred on its footprint. The lone cube is 2/16 of a cell wide in cell (0,0), so it sits
        // around x = 0.5; if it hugged the corner it would be at 0.0..0.125.
        float min_x = 1e9f, max_x = -1e9f, min_y = 1e9f;
        for (const auto& v : mesh.model_vertices) {
            if (v.z > 1.0f) continue; // only the lone cube, which is in the first row
            min_x = std::min(min_x, v.x);
            max_x = std::max(max_x, v.x);
            min_y = std::min(min_y, v.y);
        }
        check(min_x > 0.4f && max_x < 0.6f, "a model narrower than its cell is CENTRED in it");
        check(min_y == 0.0f, "and stands on the floor");
        check(std::abs(mesh.walk_height_at(0.5f, 0.5f) - 0.125f) < 0.0001f && mesh.walk_height_at(1.5f, 1.5f) == 0.0f,
              "an opted-in model records its real occupied height, while ordinary ground stays flat");

        // The unresolved name must not draw and must not blank the cell: its own tile lies flat.
        check(!mesh.vertices.empty(), "an unresolved model still leaves ground under the cell");

        // palette=game: the model must come out in the CELL's colours, not the file's. This is what
        // makes one model right on the DMG image and on the coloured DX image both, and a wrong
        // implementation looks perfectly fine in a screenshot of whichever image it was woven for.
        ShapeTable gp;
        check(gp.load_text("03 $00 flat\n03 $10 model model=cube paint=game\n", "<test>", error), "paint=game parses");
        ShapeTable fp;
        check(fp.load_text("03 $00 flat\n03 $10 model model=pillar paint=front\n", "<test>", error),
              "paint=front parses");
        check(!gp.load_text("03 $10 flat paint=game\n", "<x>", error),
              "paint= on a placement that has no model is REJECTED");

        VoxModel painted   = cube;
        painted.palette[1] = 0xFF0000FFu; // the file says RED
        VoxLibrary plib;
        plib.insert("cube", painted);
        VoxModel pillar;
        pillar.size_x = pillar.size_y = 1;
        pillar.size_z                 = 2;
        pillar.palette[1]             = 0xFF808080u;
        pillar.voxels                 = {{0, 0, 0, 1}, {0, 0, 1, 1}};
        pillar.occupancy.assign(2, 1);
        plib.insert("pillar", pillar);

        std::vector<float> pal(32 * 3, 0.0f);
        pal[0] = 0.0f;
        pal[1] = 1.0f;
        pal[2] = 0.0f; // palette 0, colour index 0: GREEN
        std::vector<std::uint8_t> one(kRoomW * kRoomH, 0x00);
        one[0] = 0x10;
        ShapeTable op;
        check(op.load_text("03 $00 flat\n03 $10 model model=cube paint=own\n", "<test>", error), "paint=own parses");
        const RoomMesh own  = build_room_mesh(one, mts, art, &op, 3, {}, 0.0f, &plib);
        const RoomMesh game = build_room_mesh(one, mts, art, &gp, 3, {}, 0.0f, &plib, pal);
        check(!own.model_vertices.empty() && !game.model_vertices.empty(), "both models are drawn");
        if (own.model_vertices.empty() || game.model_vertices.empty()) {
            std::println("      (skipping the colour checks: nothing was drawn to check)");
        } else {
            check(own.model_vertices[0].r > 0.9f && own.model_vertices[0].g < 0.1f,
                  "with paint=own the model keeps the colour in the .vox");
            check(game.model_vertices[0].g > 0.9f && game.model_vertices[0].r < 0.1f,
                  "with paint=game it takes the CELL's colour instead");
        }

        // And it follows the palette: the same model, a different scene, a different colour.
        std::vector<float> other(32 * 3, 0.0f);
        other[2]          = 1.0f; // now colour index 0 is BLUE
        const RoomMesh dx = build_room_mesh(one, mts, art, &gp, 3, {}, 0.0f, &plib, other);
        check(!dx.model_vertices.empty() && dx.model_vertices[0].b > 0.9f && dx.model_vertices[0].g < 0.1f,
              "and re-colours when the scene's palette changes — which is what DX is");

        // paint=tile, the DEFAULT and the point of the whole thing: the model is coloured by the
        // game's own tile pixels, so its faces go into the TERRAIN stream where a colour index is
        // resolved against the live palette, and NOT into the model stream at all.
        ShapeTable tp;
        check(tp.load_text("03 $00 flat\n03 $10 model model=cube\n", "<test>", error),
              "paint defaults to tile with no key at all");
        // Every atlas pixel a DIFFERENT index, so "which pixel did this face sample" is a question
        // the test can actually answer. A uniform atlas cannot tell a correct lookup from one that
        // reads pixel (0,0) for everything — which is exactly the mutation that first slipped
        // through here.
        std::vector<std::uint8_t> pixels(128 * 256);
        for (std::size_t i = 0; i < pixels.size(); ++i) pixels[i] = static_cast<std::uint8_t>(i & 3);
        std::vector<CellArt> art2(kRoomW * kRoomH);
        art2[0].sub[2].tile = art2[0].sub[3].tile = 1;
        const RoomMesh tiled                      = build_room_mesh(one, mts, art2, &tp, 3, pixels, 0.0f, &plib);
        check(tiled.model_vertices.empty(), "a tile-painted model puts NOTHING in the model stream");
        check(tiled.model_faces == 24, "and its 24-face surface goes into the terrain stream");
        // The cube is 2x2 voxels in plan, so it stands over exactly FOUR pixels of the tile and
        // must sample four DISTINCT texels — one per column, every face of a column sharing its
        // own. One distinct texel means the lookup is reading the same pixel for everything; more
        // than four means a face is sampling a pixel its column does not stand on. The flat ground
        // quads are excluded by taking only vertices above the floor.
        std::set<std::pair<float, float>> texels;
        for (const auto& v : tiled.vertices) {
            if (v.y <= 0.0f) continue;
            texels.insert({v.u, v.v});
        }
        check(texels.size() == 4,
              std::format("the 2x2 model samples one texel per column — 4 distinct, saw {}", texels.size()));

        // A facade is the other axis: this 1x1x2 pillar has only one footprint column but two
        // heights, so top-view paint sees one texel and front-view paint must see two. That is the
        // contract which keeps a door/window/crenellation in its original vertical position while
        // the .vox remains the sole authority for whether a voxel exists there.
        const RoomMesh facade = build_room_mesh(one, mts, art2, &fp, 3, pixels, 0.0f, &plib);
        std::set<std::pair<float, float>> facade_texels;
        for (const auto& v : facade.vertices) {
            if (v.y <= 0.0f) continue;
            facade_texels.insert({v.u, v.v});
        }
        check(facade.model_vertices.empty() && facade.model_faces == 10,
              "a facade-painted two-voxel pillar uses the terrain stream and culls its joined faces");
        check(facade_texels.size() == 2,
              std::format("paint=front samples one source texel per model height — 2 distinct, saw {}",
                          facade_texels.size()));

        // Without the tile pixels it must draw NOTHING and say so, never fall back to the file's
        // colours: a model silently painted in its own colours looks like a working model.
        const RoomMesh starved = build_room_mesh(one, mts, art2, &tp, 3, {}, 0.0f, &plib);
        check(starved.model_faces == 0 && starved.model_vertices.empty(),
              "with no tile pixels a tile-painted model draws nothing rather than guessing");
    }

    // An explicitly authored flat replacement is how a room removes top-down shadow pixels after
    // the thing casting them has moved into 3D. It borrows a real floor cell from the live room;
    // it must not fabricate a colour or quietly leave the original decorated tile in place.
    {
        using namespace ffa::world;
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[0] = 0x10;
        std::vector<Metatile> mts(0x20);
        std::vector<CellArt> art(kRoomW * kRoomH);
        for (auto& sub : art[0].sub) sub.tile = 15; // decorated cell, far right of atlas row
        for (auto& sub : art[1].sub) sub.tile = 0;  // live floor source, far left

        std::string error;
        ShapeTable table;
        check(table.load_text("03 $00 flat\n03 $10 flat floor=$00\n", "<test>", error),
              "an explicit flat floor replacement parses");
        const RoomMesh mesh = build_room_mesh(tiles, mts, art, &table, 3, {}, 0.0f);
        check(!mesh.vertices.empty() && mesh.vertices.front().u < 0.1f,
              "a flat floor replacement draws the borrowed live floor, not its baked decoration");
    }

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
