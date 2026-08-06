#include "world/diorama_mesh.h"

#include <algorithm>

#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr float kBlockHeight = 0.85f;   // a blocked cell rises by this much
constexpr float kWaterDepth = -0.12f;   // water sits slightly below the floor

void push_quad(std::vector<Vertex>& out, const float p[4][3], const float n[3], const float c[3]) {
    // Two triangles, counter-clockwise seen from the normal's side.
    const int order[6] = {0, 1, 2, 0, 2, 3};
    for (const int i : order) {
        out.push_back({p[i][0], p[i][1], p[i][2], n[0], n[1], n[2], c[0], c[1], c[2]});
    }
}

// The four corners of a cell's top face at height h, and the walls down to `floor`.
void push_box(std::vector<Vertex>& out, int cx, int cy, float top, float floor, const float c[3]) {
    const float x0 = static_cast<float>(cx), x1 = x0 + 1.0f;
    const float z0 = static_cast<float>(cy), z1 = z0 + 1.0f;

    const float up[3] = {0, 1, 0};
    const float t[4][3] = {{x0, top, z0}, {x0, top, z1}, {x1, top, z1}, {x1, top, z0}};
    push_quad(out, t, up, c);

    if (top <= floor) return;

    // Sides are shaded slightly darker so a flat-lit diorama still reads as three-dimensional
    // before any real lighting exists.
    const float side[3] = {c[0] * 0.72f, c[1] * 0.72f, c[2] * 0.72f};
    const float front[4][3] = {{x0, floor, z1}, {x1, floor, z1}, {x1, top, z1}, {x0, top, z1}};
    const float back[4][3] = {{x1, floor, z0}, {x0, floor, z0}, {x0, top, z0}, {x1, top, z0}};
    const float left[4][3] = {{x0, floor, z0}, {x0, floor, z1}, {x0, top, z1}, {x0, top, z0}};
    const float right[4][3] = {{x1, floor, z1}, {x1, floor, z0}, {x1, top, z0}, {x1, top, z1}};
    const float nf[3] = {0, 0, 1}, nb[3] = {0, 0, -1}, nl[3] = {-1, 0, 0}, nr[3] = {1, 0, 0};
    push_quad(out, front, nf, side);
    push_quad(out, back, nb, side);
    push_quad(out, left, nl, side);
    push_quad(out, right, nr, side);
}

}  // namespace

RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles,
                         std::span<const float> palette_rgb,
                         std::span<const std::uint8_t> cell_palette) {
    RoomMesh mesh;
    if (room_tiles.size() < kRoomW * kRoomH) {
        lucent::error("world", "room has {} cells, expected {} — no mesh built", room_tiles.size(),
                      kRoomW * kRoomH);
        return mesh;
    }
    const bool have_colour = palette_rgb.size() >= 8 * 4 * 3 && cell_palette.size() >= kRoomW * kRoomH;
    if (!have_colour) {
        lucent::warn("world",
                     "no palette data — the diorama will be flat grey, which is NOT the game's "
                     "colour (run with --dx to capture it)");
    }

    mesh.vertices.reserve(kRoomW * kRoomH * 30);
    for (int cy = 0; cy < kRoomH; ++cy) {
        for (int cx = 0; cx < kRoomW; ++cx) {
            const int i = cy * kRoomW + cx;
            const std::uint8_t mt = room_tiles[i];
            CellInfo info;
            info.metatile = mt;

            if (mt < metatiles.size()) {
                const Metatile& m = metatiles[mt];
                if (m.walkable()) {
                    info.height = 0.0f;
                    info.source = HeightSource::kFloor;
                } else if (m.swimmable()) {
                    info.height = kWaterDepth;
                    info.source = HeightSource::kWaterSurface;
                } else {
                    info.height = kBlockHeight;
                    info.source = HeightSource::kBlockedGuess;
                }
            } else {
                // Out of range: the map's table does not define this metatile. Raised and flagged
                // rather than silently treated as floor.
                info.height = kBlockHeight;
                info.source = HeightSource::kBlockedGuess;
            }
            mesh.cells[i] = info;

            float colour[3] = {0.55f, 0.55f, 0.58f};
            if (have_colour) {
                const int pal = cell_palette[i] & 7;
                // Colour 1 of the palette reads as the cell's dominant tone better than colour 0,
                // which is usually the lightest and washes the diorama out.
                const std::size_t base = (static_cast<std::size_t>(pal) * 4 + 1) * 3;
                colour[0] = palette_rgb[base];
                colour[1] = palette_rgb[base + 1];
                colour[2] = palette_rgb[base + 2];
            }
            push_box(mesh.vertices, cx, cy, info.height, kWaterDepth - 0.3f, colour);
        }
    }

    lucent::info("world", "room mesh: {} vertices, {} of {} cells raised from a PASSABILITY GUESS",
                 mesh.vertices.size(), mesh.guessed_cells(), kRoomW * kRoomH);
    return mesh;
}

SpriteBatch build_sprite_batch(std::span<const std::uint8_t> oam, bool tall) {
    SpriteBatch batch;
    if (oam.size() < 160) {
        lucent::error("world", "OAM is {} bytes, expected 160 — no sprites built", oam.size());
        return batch;
    }
    const float h = tall ? 16.0f : 8.0f;

    for (int i = 0; i < 40; ++i) {
        const int oy = oam[i * 4];
        const int ox = oam[i * 4 + 1];
        if (oy == 0 || oy >= 160) continue;          // parked offscreen
        ++batch.oam_entries_seen;

        const int tile = tall ? (oam[i * 4 + 2] & 0xFE) : oam[i * 4 + 2];
        const std::uint8_t attr = oam[i * 4 + 3];
        const bool flip_x = (attr & 0x20) != 0;
        const bool flip_y = (attr & 0x40) != 0;

        // Screen position -> world. A metatile is 16 px and one world unit, and OAM is biased by
        // (+8, +16), so the sprite's foot lands where the entity actually stands.
        const float wx = (ox - 8) / 16.0f;
        const float wz = (oy - 16 + h) / 16.0f;

        // Quad corners as camera-space offsets in world units; the shader turns them into a
        // camera-facing billboard standing on the floor.
        const float half_w = 8.0f / 16.0f * 0.5f;
        const float height = h / 16.0f;
        float u0 = (tile % 16) / 16.0f, u1 = u0 + 1.0f / 16.0f;
        float v0 = (tile / 16) / 16.0f, v1 = v0 + (tall ? 2.0f : 1.0f) / 16.0f;
        if (flip_x) std::swap(u0, u1);
        if (flip_y) std::swap(v0, v1);

        const SpriteVertex quad[4] = {
            {wx, 0.0f, wz, u0, v1, -half_w, 0.0f},
            {wx, 0.0f, wz, u1, v1,  half_w, 0.0f},
            {wx, 0.0f, wz, u1, v0,  half_w, height},
            {wx, 0.0f, wz, u0, v0, -half_w, height},
        };
        for (const int k : {0, 1, 2, 0, 2, 3}) batch.vertices.push_back(quad[k]);
        ++batch.quads;
    }

    if (batch.oam_entries_seen == 0) {
        lucent::warn("world", "no visible OAM entries — the scene will have NO characters in it");
    } else {
        lucent::info("world", "sprites: {} quads from {} visible OAM entries", batch.quads,
                     batch.oam_entries_seen);
    }
    return batch;
}

}  // namespace ffa::world
