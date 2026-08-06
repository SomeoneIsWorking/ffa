#include "world/diorama_mesh.h"

#include <algorithm>

#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr float kTallHeight = 0.92f;    // blocks land AND air: wall, tree, cliff
constexpr float kLowHeight = 0.34f;     // blocks land but not air: furniture, rock, bush
constexpr float kWaterDepth = -0.12f;   // water sits slightly below the floor
constexpr float kSkirtDepth = -0.30f;   // how far the diorama's base extends below the floor

// The BG atlas is 16 tiles across and 32 down: 256 slots per VRAM bank, bank 1 stacked under
// bank 0, so a slot number carries its bank.
constexpr int kAtlasCols = 16;
constexpr int kAtlasRows = 32;

// One quad. `art` names the atlas slot, the palette and the flips, exactly as the CGB attribute
// byte does. `side` is -1 for a textured top face; on a side face it is the height fraction at each
// of the four corners, in the same order as `p`.
void push_quad(std::vector<Vertex>& out, const float p[4][3], const float n[3],
               const CellArt::Sub& art, const float shade[4], const float side[4]) {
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
                       shade[i], side[i]});
    }
}

// A cell: its top face as the four 8x8 tiles the game is drawing there, and flat gradient sides
// where it is raised. `ao` is the per-corner ambient occlusion of the top face, in the same
// quadrant order as the art.
void push_cell(std::vector<Vertex>& out, int cx, int cy, float top, float floor,
               const CellArt& art, const std::array<float, 4>& ao) {
    const float x0 = static_cast<float>(cx), z0 = static_cast<float>(cy);
    const float up[3] = {0, 1, 0};
    const float flat[4] = {-1.0f, -1.0f, -1.0f, -1.0f};

    for (int q = 0; q < 4; ++q) {
        const float sx = x0 + (q % 2) * 0.5f, sz = z0 + (q / 2) * 0.5f;
        const float quad[4][3] = {{sx, top, sz},
                                  {sx, top, sz + 0.5f},
                                  {sx + 0.5f, top, sz + 0.5f},
                                  {sx + 0.5f, top, sz}};
        const float shade[4] = {ao[q], ao[q], ao[q], ao[q]};
        push_quad(out, quad, up, art.sub[q], shade, flat);
    }
    if (top <= floor) return;

    const float x1 = x0 + 1.0f, z1 = z0 + 1.0f;
    const float nf[3] = {0, 0, 1}, nb[3] = {0, 0, -1}, nl[3] = {-1, 0, 0}, nr[3] = {1, 0, 0};
    // Corner order matches push_quad's: base, base, top, top.
    const float grad[4] = {0.0f, 0.0f, 1.0f, 1.0f};
    const float front[4][3] = {{x0, floor, z1}, {x1, floor, z1}, {x1, top, z1}, {x0, top, z1}};
    const float back[4][3] = {{x1, floor, z0}, {x0, floor, z0}, {x0, top, z0}, {x1, top, z0}};
    const float left[4][3] = {{x0, floor, z0}, {x0, floor, z1}, {x0, top, z1}, {x0, top, z0}};
    const float right[4][3] = {{x1, floor, z1}, {x1, floor, z0}, {x1, top, z0}, {x1, top, z1}};
    const float lit[4] = {1.0f, 1.0f, 1.0f, 1.0f};
    push_quad(out, front, nf, art.sub[2], lit, grad);
    push_quad(out, back, nb, art.sub[0], lit, grad);
    push_quad(out, left, nl, art.sub[2], lit, grad);
    push_quad(out, right, nr, art.sub[3], lit, grad);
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

    // Heights first: ambient occlusion needs to know a cell's neighbours before any of them is
    // emitted.
    for (int i = 0; i < kRoomW * kRoomH; ++i) {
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
            } else if (m.low_obstacle()) {
                info.height = kLowHeight;
                info.source = HeightSource::kLowObstacle;
            } else {
                info.height = kTallHeight;
                info.source = HeightSource::kTallBlock;
            }
        } else {
            // A metatile the map does not define. Raised, and counted, rather than silently floor.
            info.height = kTallHeight;
            info.source = HeightSource::kTallBlock;
        }
        mesh.cells[i] = info;
    }

    // A cell outside the room is treated as raised, so the room's own edge darkens rather than
    // reading as an open floor that stops.
    const auto raised_above = [&](int cx, int cy, float h) {
        if (cx < 0 || cy < 0 || cx >= kRoomW || cy >= kRoomH) return true;
        return mesh.cells[cy * kRoomW + cx].height > h + 0.05f;
    };

    mesh.vertices.reserve(kRoomW * kRoomH * 60);
    for (int cy = 0; cy < kRoomH; ++cy) {
        for (int cx = 0; cx < kRoomW; ++cx) {
            const int i = cy * kRoomW + cx;
            const float h = mesh.cells[i].height;

            // Per-quadrant ambient occlusion from the three neighbours that quadrant touches. This
            // is what puts a cell's own shadow on the floor beside it; without it every surface is
            // uniformly lit and the room reads as flat cardboard.
            std::array<float, 4> ao{};
            for (int q = 0; q < 4; ++q) {
                const int dx = (q % 2) ? 1 : -1, dy = (q / 2) ? 1 : -1;
                const int n = static_cast<int>(raised_above(cx + dx, cy, h)) +
                              static_cast<int>(raised_above(cx, cy + dy, h)) +
                              static_cast<int>(raised_above(cx + dx, cy + dy, h));
                ao[q] = 1.0f - 0.15f * static_cast<float>(n);
            }
            push_cell(mesh.vertices, cx, cy, h, kSkirtDepth,
                      have_art ? art[i] : CellArt{}, ao);
        }
    }

    int low = 0, tall = 0;
    for (const auto& c : mesh.cells) {
        if (c.source == HeightSource::kLowObstacle) ++low;
        if (c.source == HeightSource::kTallBlock) ++tall;
    }
    lucent::info("world",
                 "room mesh: {} vertices, {} of {} cells raised from the ROM's passability flags "
                 "({} tall, {} low) — two LEVELS, not per-metatile shapes",
                 mesh.vertices.size(), mesh.classed_cells(), kRoomW * kRoomH, tall, low);
    return mesh;
}

SpriteBatch build_sprite_batch(std::span<const std::uint8_t> oam, bool tall) {
    SpriteBatch batch;
    if (oam.size() < 160) {
        lucent::error("world", "OAM is {} bytes, expected 160 — no sprites built", oam.size());
        return batch;
    }
    const float h = tall ? 16.0f : 8.0f;
    // Contact shadows go in their own list so every one of them is drawn before any character:
    // they are blended, and a character already in the depth buffer would stop the blend.
    std::vector<SpriteVertex> shadows;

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

        // A contact shadow on the floor. Without one a billboard has no visible connection to the
        // ground and reads as floating — the single cheapest thing that makes a character look
        // like it is standing in the room rather than pasted over it. Marked by a negative palette.
        {
            const float rx = 0.30f, rz = 0.19f, y = 0.02f;
            const SpriteVertex q[4] = {{wx - rx, y, wz - rz, 0.0f, 0.0f, 0.0f, 0.0f, -1.0f},
                                       {wx + rx, y, wz - rz, 1.0f, 0.0f, 0.0f, 0.0f, -1.0f},
                                       {wx + rx, y, wz + rz, 1.0f, 1.0f, 0.0f, 0.0f, -1.0f},
                                       {wx - rx, y, wz + rz, 0.0f, 1.0f, 0.0f, 0.0f, -1.0f}};
            for (const int k : {0, 1, 2, 0, 2, 3}) shadows.push_back(q[k]);
        }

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

    batch.vertices.insert(batch.vertices.begin(), shadows.begin(), shadows.end());
    batch.shadow_vertices = static_cast<int>(shadows.size());

    if (batch.oam_entries_seen == 0) {
        lucent::warn("world", "no visible OAM entries — the scene will have NO characters in it");
    } else {
        lucent::info("world", "sprites: {} quads from {} visible OAM entries", batch.quads,
                     batch.oam_entries_seen);
    }
    return batch;
}

}  // namespace ffa::world
