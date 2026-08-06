#include "world/diorama_mesh.h"

#include <algorithm>

#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr float kBlockHeight = 0.85f;   // a blocked cell rises by this much
constexpr float kWaterDepth = -0.12f;   // water sits slightly below the floor

// The BG atlas is 16 tiles across and 32 down: 256 slots per VRAM bank, bank 1 stacked under
// bank 0, so a slot number carries its bank.
constexpr int kAtlasCols = 16;
constexpr int kAtlasRows = 32;

// One textured quad. `art` names the atlas slot, the palette and the flips, exactly as the CGB
// attribute byte does.
void push_quad(std::vector<Vertex>& out, const float p[4][3], const float n[3],
               const CellArt::Sub& art, float shade) {
    float u0 = (art.tile % kAtlasCols) / static_cast<float>(kAtlasCols);
    float u1 = u0 + 1.0f / kAtlasCols;
    float v0 = (art.tile / kAtlasCols) / static_cast<float>(kAtlasRows);
    float v1 = v0 + 1.0f / kAtlasRows;
    if (art.flip_x) std::swap(u0, u1);
    if (art.flip_y) std::swap(v0, v1);
    const float uv[4][2] = {{u0, v0}, {u0, v1}, {u1, v1}, {u1, v0}};
    const float palette = static_cast<float>(art.palette);
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        out.push_back({p[i][0], p[i][1], p[i][2], n[0], n[1], n[2], uv[i][0], uv[i][1], palette,
                       shade});
    }
}

// A cell: its top face as the four 8x8 tiles the game is drawing there, and side walls where it is
// raised. Each side is two stacked quads carrying the cell's own upper and lower tiles, so a wall's
// face reads as that wall rather than one tile smeared over the whole height.
void push_cell(std::vector<Vertex>& out, int cx, int cy, float top, float floor,
               const CellArt& art) {
    const float x0 = static_cast<float>(cx), z0 = static_cast<float>(cy);
    const float up[3] = {0, 1, 0};

    for (int q = 0; q < 4; ++q) {
        const float sx = x0 + (q % 2) * 0.5f, sz = z0 + (q / 2) * 0.5f;
        const float quad[4][3] = {{sx, top, sz},
                                  {sx, top, sz + 0.5f},
                                  {sx + 0.5f, top, sz + 0.5f},
                                  {sx + 0.5f, top, sz}};
        push_quad(out, quad, up, art.sub[q], 1.0f);
    }
    if (top <= floor) return;

    const float z1 = z0 + 1.0f;
    const float mid = (top + floor) * 0.5f;
    const float nf[3] = {0, 0, 1}, nb[3] = {0, 0, -1}, nl[3] = {-1, 0, 0}, nr[3] = {1, 0, 0};

    // Each side is a 2x2 grid of the cell's own tiles rather than one tile smeared over the whole
    // height, so a wall's face keeps its courses.
    for (int row = 0; row < 2; ++row) {
        const float hi = row == 0 ? top : mid, lo = row == 0 ? mid : floor;
        for (int col = 0; col < 2; ++col) {
            const float a = x0 + col * 0.5f, b = a + 0.5f;
            const float za = z0 + col * 0.5f, zb = za + 0.5f;
            const CellArt::Sub& s = art.sub[row * 2 + col];
            const CellArt::Sub& sm = art.sub[row * 2 + (1 - col)];
            const float front[4][3] = {{a, lo, z1}, {b, lo, z1}, {b, hi, z1}, {a, hi, z1}};
            const float back[4][3] = {{b, lo, z0}, {a, lo, z0}, {a, hi, z0}, {b, hi, z0}};
            const float left[4][3] = {{x0, lo, za}, {x0, lo, zb}, {x0, hi, zb}, {x0, hi, za}};
            const float right[4][3] = {{x0 + 1.0f, lo, zb}, {x0 + 1.0f, lo, za},
                                       {x0 + 1.0f, hi, za}, {x0 + 1.0f, hi, zb}};
            push_quad(out, front, nf, s, 0.72f);
            push_quad(out, back, nb, sm, 0.52f);
            push_quad(out, left, nl, s, 0.60f);
            push_quad(out, right, nr, sm, 0.60f);
        }
    }
}

}  // namespace

RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles,
                         std::span<const CellArt> art) {
    RoomMesh mesh;
    if (room_tiles.size() < kRoomW * kRoomH) {
        lucent::error("world", "room has {} cells, expected {} — no mesh built", room_tiles.size(),
                      kRoomW * kRoomH);
        return mesh;
    }
    const bool have_art = art.size() >= kRoomW * kRoomH;
    if (!have_art) {
        lucent::error("world",
                      "no BG tilemap art for this room ({} of {} cells) — the diorama will be "
                      "UNTEXTURED, not wrong-textured",
                      art.size(), kRoomW * kRoomH);
    }

    mesh.vertices.reserve(kRoomW * kRoomH * 120);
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
                info.height = kBlockHeight;
                info.source = HeightSource::kBlockedGuess;
            }
            mesh.cells[i] = info;
            push_cell(mesh.vertices, cx, cy, info.height, kWaterDepth - 0.35f,
                      have_art ? art[i] : CellArt{});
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
        // CGB: attribute bits 0-2 are the OBJ palette, bit 3 the VRAM bank. The atlas stacks the
        // banks, so the bank becomes part of the slot number.
        const float palette = static_cast<float>(attr & 0x07);
        const int bank = (attr & 0x08) ? 256 : 0;

        // Screen position -> world. A metatile is 16 px and one world unit, and OAM is biased by
        // (+8, +16), so the sprite's foot lands where the entity actually stands.
        const float wx = (ox - 8) / 16.0f;
        const float wz = (oy - 16 + h) / 16.0f;
        const float half_w = 8.0f / 16.0f * 0.5f;

        // An 8x16 sprite is TWO tiles, n and n+1, and they are consecutive in VRAM — which in a
        // 16-wide atlas puts them side by side, not stacked. Spanning two atlas ROWS therefore drew
        // the tile 16 slots later as the sprite's lower half, which is what turned the characters
        // into garbage. Each half gets its own quad and its own single-tile UVs instead.
        const int halves = tall ? 2 : 1;
        for (int half = 0; half < halves; ++half) {
            // Y-flip swaps which tile is on top as well as flipping within each tile.
            const int slot = bank + tile + (flip_y ? (halves - 1 - half) : half);
            float u0 = (slot % 16) / 16.0f, u1 = u0 + 1.0f / 16.0f;
            float v0 = (slot / 16) / 32.0f, v1 = v0 + 1.0f / 32.0f;
            if (flip_x) std::swap(u0, u1);
            if (flip_y) std::swap(v0, v1);

            // Bottom-up: half 0 is the sprite's TOP half, so it sits higher off the floor.
            const float y_lo = (halves - 1 - half) * 8.0f / 16.0f;
            const float y_hi = y_lo + 8.0f / 16.0f;

            // Quad corners as camera-space offsets in world units; the shader turns them into a
            // camera-facing billboard standing on the floor.
            const SpriteVertex quad[4] = {
                {wx, 0.0f, wz, u0, v1, -half_w, y_lo, palette},
                {wx, 0.0f, wz, u1, v1,  half_w, y_lo, palette},
                {wx, 0.0f, wz, u1, v0,  half_w, y_hi, palette},
                {wx, 0.0f, wz, u0, v0, -half_w, y_hi, palette},
            };
            for (const int k : {0, 1, 2, 0, 2, 3}) batch.vertices.push_back(quad[k]);
            ++batch.quads;
        }
        lucent::debug("render",
                      "  OAM {:2}: screen ({},{}) tile ${:02x} attr ${:02x} -> foot ({:.2f}, {:.2f})",
                      i, ox, oy, tile, attr, wx, wz);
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
