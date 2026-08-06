#include "world/diorama_mesh.h"

#include <algorithm>

#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr float kBlockHeight = 0.85f;   // a blocked cell rises by this much
constexpr float kWaterDepth = -0.12f;   // water sits slightly below the floor

// One textured quad. `tile` indexes the BG atlas (16x16 tiles of 8x8).
void push_quad(std::vector<Vertex>& out, const float p[4][3], const float n[3], int tile,
               float palette, float shade) {
    const float u0 = (tile % 16) / 16.0f, u1 = u0 + 1.0f / 16.0f;
    const float v0 = (tile / 16) / 16.0f, v1 = v0 + 1.0f / 16.0f;
    const float uv[4][2] = {{u0, v0}, {u0, v1}, {u1, v1}, {u1, v0}};
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        out.push_back({p[i][0], p[i][1], p[i][2], n[0], n[1], n[2], uv[i][0], uv[i][1], palette,
                       shade});
    }
}

// A cell: its top face as four 8x8 tiles carrying the metatile's own artwork, and side walls where
// it is raised. Sides reuse the metatile's lower tiles so a wall's face still looks like the wall.
void push_cell(std::vector<Vertex>& out, int cx, int cy, float top, float floor,
               const std::array<std::uint8_t, 4>& tiles, float palette) {
    const float x0 = static_cast<float>(cx), z0 = static_cast<float>(cy);
    const float up[3] = {0, 1, 0};

    for (int q = 0; q < 4; ++q) {
        const float sx = x0 + (q % 2) * 0.5f, sz = z0 + (q / 2) * 0.5f;
        const float quad[4][3] = {{sx, top, sz},
                                  {sx, top, sz + 0.5f},
                                  {sx + 0.5f, top, sz + 0.5f},
                                  {sx + 0.5f, top, sz}};
        push_quad(out, quad, up, tiles[q], palette, 1.0f);
    }
    if (top <= floor) return;

    const float x1 = x0 + 1.0f, z1 = z0 + 1.0f;
    const int lo_l = tiles[2], lo_r = tiles[3];
    const float front[4][3] = {{x0, floor, z1}, {x1, floor, z1}, {x1, top, z1}, {x0, top, z1}};
    const float back[4][3] = {{x1, floor, z0}, {x0, floor, z0}, {x0, top, z0}, {x1, top, z0}};
    const float left[4][3] = {{x0, floor, z0}, {x0, floor, z1}, {x0, top, z1}, {x0, top, z0}};
    const float right[4][3] = {{x1, floor, z1}, {x1, floor, z0}, {x1, top, z0}, {x1, top, z1}};
    const float nf[3] = {0, 0, 1}, nb[3] = {0, 0, -1}, nl[3] = {-1, 0, 0}, nr[3] = {1, 0, 0};
    push_quad(out, front, nf, lo_l, palette, 0.62f);
    push_quad(out, back, nb, lo_r, palette, 0.50f);
    push_quad(out, left, nl, lo_l, palette, 0.56f);
    push_quad(out, right, nr, lo_r, palette, 0.56f);
}

}  // namespace

RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles,
                         std::span<const std::uint8_t> cell_palette) {
    RoomMesh mesh;
    if (room_tiles.size() < kRoomW * kRoomH) {
        lucent::error("world", "room has {} cells, expected {} — no mesh built", room_tiles.size(),
                      kRoomW * kRoomH);
        return mesh;
    }
    const bool have_palettes = cell_palette.size() >= kRoomW * kRoomH;

    mesh.vertices.reserve(kRoomW * kRoomH * 48);
    for (int cy = 0; cy < kRoomH; ++cy) {
        for (int cx = 0; cx < kRoomW; ++cx) {
            const int i = cy * kRoomW + cx;
            const std::uint8_t mt = room_tiles[i];
            CellInfo info;
            info.metatile = mt;

            std::array<std::uint8_t, 4> tiles{};
            if (mt < metatiles.size()) {
                const Metatile& m = metatiles[mt];
                tiles = m.tiles;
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
                info.height = kBlockHeight;
                info.source = HeightSource::kBlockedGuess;
            }
            mesh.cells[i] = info;
            const float pal = have_palettes ? static_cast<float>(cell_palette[i] & 7) : 0.0f;
            push_cell(mesh.vertices, cx, cy, info.height, kWaterDepth - 0.35f, tiles, pal);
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
