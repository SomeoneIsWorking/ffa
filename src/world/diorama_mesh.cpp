#include "world/diorama_mesh.h"

#include <algorithm>
#include <cmath>
#include <format>
#include <string>

#include "lucent/log.h"

namespace ffa::world {
namespace {

// The BG atlas is 16 tiles across and 32 down: 256 slots per VRAM bank, bank 1 stacked under
// bank 0, so a slot number carries its bank.
constexpr int kAtlasCols = 16;
constexpr int kAtlasRows = 32;
constexpr float kHalfTexelU = 0.5f / (kAtlasCols * 8);
constexpr float kHalfTexelV = 0.5f / (kAtlasRows * 8);

// How much darker a standing picture is than the ground. Not a lighting model — a single step that
// keeps a standing object from washing into the floor behind it.
constexpr float kStandingShade = 0.94f;

// How much darker each face of a voxel column is than its top. Not a lighting model — a flat step
// per direction, which is what gives a mass of same-coloured cubes any form at all. The lit side is
// the one the diorama's key light comes from.
// Gentle, because the palette these sample from is already dark: the Game Boy's four shades run to
// near-black, so a face step tuned as if the colours were mid-tones drove every side of every
// column into the shadows and the rocks came out as silhouettes.
constexpr float kFaceFront = 0.96f;   // +z, toward the camera
constexpr float kFaceBack = 0.80f;    // -z
constexpr float kFaceLeft = 1.04f;    // -x, the lit side — brightened, not just less dark
constexpr float kFaceRight = 0.86f;   // +x

// One quad of the game's artwork. `art` names the atlas slot, the palette and the flips, exactly as
// the CGB attribute byte does. Everything here is textured: no face is ever filled with an invented
// colour, because the fabricated vertical faces are precisely what this renderer stopped doing.
void push_quad(std::vector<Vertex>& out, const float p[4][3], const float n[3],
               const CellArt::Sub& art, float shade) {
    // Inset by half a texel. A quad's edge UV lands exactly on the boundary between two atlas
    // tiles, and nearest sampling there can pick the neighbour — which drew a faint seam along
    // every metatile edge across the floor.
    float u0 = (art.tile % kAtlasCols) / static_cast<float>(kAtlasCols) + kHalfTexelU;
    float u1 = u0 + 1.0f / kAtlasCols - 2.0f * kHalfTexelU;
    float v0 = (art.tile / kAtlasCols) / static_cast<float>(kAtlasRows) + kHalfTexelV;
    float v1 = v0 + 1.0f / kAtlasRows - 2.0f * kHalfTexelV;
    if (art.flip_x) std::swap(u0, u1);
    if (art.flip_y) std::swap(v0, v1);
    const float uv[4][2] = {{u0, v0}, {u0, v1}, {u1, v1}, {u1, v0}};
    const float palette = static_cast<float>(art.palette);
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        out.push_back({p[i][0], p[i][1], p[i][2], n[0], n[1], n[2], uv[i][0], uv[i][1], palette,
                       shade});
    }
}

// The metatile's 2x2 artwork lying FLAT on the ground at height `y`, as four quads. `shade_at` is
// sampled per corner in cell-local 0..1 coordinates so ambient occlusion interpolates across the
// whole cell instead of stepping at each quadrant's edge.
template <typename ShadeAt>
void push_ground(std::vector<Vertex>& out, float x0, float z0, float x1, float z1, float y,
                 const CellArt& art, ShadeAt shade_at) {
    const float up[3] = {0, 1, 0};
    for (int q = 0; q < 4; ++q) {
        const int qx = q % 2, qz = q / 2;
        const float ax = x0 + (x1 - x0) * (qx * 0.5f), bx = x0 + (x1 - x0) * ((qx + 1) * 0.5f);
        const float az = z0 + (z1 - z0) * (qz * 0.5f), bz = z0 + (z1 - z0) * ((qz + 1) * 0.5f);
        const float quad[4][3] = {{ax, y, az}, {ax, y, bz}, {bx, y, bz}, {bx, y, az}};
        // Corner order matches `quad`. push_quad's UV order is (u0,v0),(u0,v1),(u1,v1),(u1,v0), so
        // +z is "down" in the picture, which is how the room is laid out on screen.
        //
        // Written out here rather than through push_quad because ambient occlusion needs a shade
        // per CORNER — one flat value per quadrant left hard-edged half-cell squares on the floor.
        const float shade[4] = {shade_at(qx * 0.5f, qz * 0.5f),
                                shade_at(qx * 0.5f, (qz + 1) * 0.5f),
                                shade_at((qx + 1) * 0.5f, (qz + 1) * 0.5f),
                                shade_at((qx + 1) * 0.5f, qz * 0.5f)};
        const CellArt::Sub& sub = art.sub[q];
        float u0 = (sub.tile % kAtlasCols) / static_cast<float>(kAtlasCols) + kHalfTexelU;
        float u1 = u0 + 1.0f / kAtlasCols - 2.0f * kHalfTexelU;
        float v0 = (sub.tile / kAtlasCols) / static_cast<float>(kAtlasRows) + kHalfTexelV;
        float v1 = v0 + 1.0f / kAtlasRows - 2.0f * kHalfTexelV;
        if (sub.flip_x) std::swap(u0, u1);
        if (sub.flip_y) std::swap(v0, v1);
        const float uv[4][2] = {{u0, v0}, {u0, v1}, {u1, v1}, {u1, v0}};
        const float pal = static_cast<float>(sub.palette);
        for (const int i : {0, 1, 2, 0, 2, 3}) {
            out.push_back({quad[i][0], quad[i][1], quad[i][2], up[0], up[1], up[2], uv[i][0],
                           uv[i][1], pal, shade[i]});
        }
    }
}

// Artwork STANDING UP. `arts` is a `cols` x `rows` block of metatiles in row-major order, and each
// contributes its 2x2 sub-tiles, so the plane carries the whole object's picture however many cells
// it spans — a two-cell-wide tree is one image on one quad, not two half-trees side by side.
//
// The picture is used exactly as the game draws it. Nothing is stretched onto a face that does not
// exist, which was the whole defect: a Game Boy metatile is drawn from above and contains no
// picture of the object's side, so an extruded box could only ever be painted with a fabrication.
//
// `base` is the bottom-left corner of the plane as seen from the front, `right` spans it to the
// bottom-right, and `up` spans it to the top.
void push_standing(std::vector<Vertex>& out, const float base[3], const float right[3],
                   const float up[3], const float n[3], const CellArt* arts, int cols, int rows,
                   float shade) {
    const float du = 1.0f / (cols * 2), dv = 1.0f / (rows * 2);
    const auto at = [&](float u, float v, float o[3]) {
        for (int i = 0; i < 3; ++i) o[i] = base[i] + right[i] * u + up[i] * v;
    };
    for (int cell = 0; cell < cols * rows; ++cell) {
        const int cell_x = cell % cols, cell_y = cell / cols;
        for (int q = 0; q < 4; ++q) {
            const int qx = q % 2, qy = q / 2;
            const int sx = cell_x * 2 + qx;
            // Row 0 of the artwork is the TOP of the plane, so the block's first row takes the
            // highest band.
            const int sy = cell_y * 2 + qy;
            const float a = sx * du, b = a + du;
            const float hi = 1.0f - sy * dv, lo = hi - dv;
            float quad[4][3];
            at(a, hi, quad[0]);   // top-left of this sub-tile
            at(a, lo, quad[1]);   // bottom-left
            at(b, lo, quad[2]);   // bottom-right
            at(b, hi, quad[3]);   // top-right
            push_quad(out, quad, n, arts[cell].sub[q], shade);
        }
    }
}

// ── voxels ──────────────────────────────────────────────────────────────────────────────────────
// The atlas is 16 tiles across; a metatile's 16x16 pixels come from its four 8x8 sub-tiles.
struct Texel {
    float u, v;              // centre of this pixel in the atlas
    std::uint8_t index;      // its colour index 0..3
    std::uint8_t palette;
};

// Where pixel (px, py) of a metatile lives in the atlas, honouring each sub-tile's own flips.
Texel texel_of(const CellArt& art, std::span<const std::uint8_t> pixels, int px, int py) {
    const int q = (py / 8) * 2 + (px / 8);
    const CellArt::Sub& sub = art.sub[q];
    int lx = px % 8, ly = py % 8;
    if (sub.flip_x) lx = 7 - lx;
    if (sub.flip_y) ly = 7 - ly;
    const int ax = (sub.tile % kAtlasCols) * 8 + lx;
    const int ay = (sub.tile / kAtlasCols) * 8 + ly;
    Texel t;
    t.u = (ax + 0.5f) / (kAtlasCols * 8);
    t.v = (ay + 0.5f) / (kAtlasRows * 8);
    t.palette = sub.palette;
    const std::size_t o = static_cast<std::size_t>(ay) * (kAtlasCols * 8) + ax;
    t.index = o < pixels.size() ? pixels[o] : 0;
    return t;
}

// One face of a voxel column. Every corner samples the SAME texel, so the face is a flat patch of
// the game's own colour — which is the whole point: a solid voxel has no side artwork to invent.
void push_voxel_face(std::vector<Vertex>& out, const float p[4][3], const float n[3],
                     const Texel& t, float shade) {
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        out.push_back({p[i][0], p[i][1], p[i][2], n[0], n[1], n[2], t.u, t.v,
                       static_cast<float>(t.palette), shade});
    }
}

// ── hand-woven models ───────────────────────────────────────────────────────────────────────────
// One cube face of a .vox model, in the model's own colour. There is no texture and no palette
// lookup at draw time: the colour came out of the file and is written straight into the vertices.
void push_model_face(std::vector<ModelVertex>& out, const float p[4][3], const float n[3],
                     std::uint32_t rgba, float shade) {
    const float r = (rgba & 0xFF) / 255.0f;
    const float g = (rgba >> 8 & 0xFF) / 255.0f;
    const float b = (rgba >> 16 & 0xFF) / 255.0f;
    for (const int i : {0, 1, 2, 0, 2, 3})
        out.push_back({p[i][0], p[i][1], p[i][2], n[0], n[1], n[2], r, g, b, shade});
}

// Emits a model standing on cell (x0, z0). Returns how many faces it came to.
//
// The model is placed by its own size, never scaled to fit: one model voxel is 1/16 of a cell, so a
// 16x16x16 model fills the cell exactly and anything else hangs over or falls short VISIBLY. That
// is deliberate — a model quietly stretched to the cell would make a mis-sized file look correct,
// and the size is the one thing the author can fix in seconds. `h=` scales the height on purpose,
// for a model reused at two sizes; `lift=` raises it off the floor.
//
// It is CENTRED on its FOOTPRINT — `cells_w` x `cells_h` cells starting at (x0, z0) — and stands on
// the floor. A stool is not 16 voxels wide and nothing about it says which corner to hug, so the
// middle is the only answer that does not have to be authored. A model wider than its footprint
// therefore overhangs both sides evenly, which reads as a model too big rather than as a model in
// the wrong place.
//
// The footprint is the whole GROUP where the cells were grouped: a bed is two metatiles because the
// ROM gives its head and its foot different passability, and one bed is one model spanning both,
// not two half-beds side by side. That is the rule the standing-picture placement already follows.
//
// A face is emitted only where the neighbouring voxel is empty, which for a solid model is the
// difference between a few hundred faces and several thousand.
//
// WHERE THE SURFACE COMES FROM. The shape is the author's and has to be: no amount of reverse
// engineering recovers what a bed looks like from the side, because the ROM's picture of it is
// 16x16 pixels seen from directly above. The SURFACE is a different question, and the honest answer
// is the same one the extruded `voxel` placement gives — the game's own pixels. With paint=tile
// (the default) every voxel is coloured by the metatile pixel directly ABOVE it, top and sides
// alike, so a woven model is the game's object converted into voxels rather than a separate drawing
// standing where the object was. Those faces go into the TERRAIN vertex stream, not the model
// stream, because that stream already resolves a colour index against the live palette in the
// shader: same atlas, same palette, same VRAM bank, same everything the flat tile gets.
//
// `painter` maps a voxel column of the footprint to its texel, or returns false where the model
// overhangs the cells it was placed on and there is no pixel above it to take.
template <typename Painter>
int emit_model_tiled(std::vector<Vertex>& out, const VoxModel& m, float x0, float z0, int cells_w,
                     int cells_h, const ShapeSpec& spec, Painter painter, int& unpainted) {
    constexpr float kV = 1.0f / kVoxelsPerCell;
    const float scale_y = spec.height > 0.0f ? spec.height / m.cells_y() : 1.0f;
    const float ox = x0 + (static_cast<float>(cells_w) - m.cells_x()) * 0.5f;
    const float oz = z0 + (static_cast<float>(cells_h) - m.cells_z()) * 0.5f;
    // Which pixel of the footprint this voxel column stands on. The model is centred, so the offset
    // is in voxels and can be negative where the model is wider than the cells under it.
    const int px_off = static_cast<int>(std::lround((ox - x0) * kVoxelsPerCell));
    const int pz_off = static_cast<int>(std::lround((oz - z0) * kVoxelsPerCell));
    int faces = 0;
    for (const auto& v : m.voxels) {
        Texel t;
        if (!painter(px_off + v.x, pz_off + (m.size_y - 1 - v.y), t)) {
            ++unpainted;
            continue;
        }
        const float wx = ox + v.x * kV;
        const float wy = spec.lift + v.z * kV * scale_y;
        const float wz = oz + (m.size_y - 1 - v.y) * kV;
        const float ex = wx + kV, ey = wy + kV * scale_y, ez = wz + kV;

        if (!m.solid(v.x, v.y, v.z + 1)) {
            const float f[4][3] = {{wx, ey, wz}, {wx, ey, ez}, {ex, ey, ez}, {ex, ey, wz}};
            const float n[3] = {0, 1, 0};
            push_voxel_face(out, f, n, t, 1.0f);
            ++faces;
        }
        if (!m.solid(v.x, v.y, v.z - 1)) {
            const float f[4][3] = {{wx, wy, ez}, {wx, wy, wz}, {ex, wy, wz}, {ex, wy, ez}};
            const float n[3] = {0, -1, 0};
            push_voxel_face(out, f, n, t, kFaceBack);
            ++faces;
        }
        if (!m.solid(v.x, v.y - 1, v.z)) {
            const float f[4][3] = {{wx, wy, ez}, {ex, wy, ez}, {ex, ey, ez}, {wx, ey, ez}};
            const float n[3] = {0, 0, 1};
            push_voxel_face(out, f, n, t, kFaceFront);
            ++faces;
        }
        if (!m.solid(v.x, v.y + 1, v.z)) {
            const float f[4][3] = {{ex, wy, wz}, {wx, wy, wz}, {wx, ey, wz}, {ex, ey, wz}};
            const float n[3] = {0, 0, -1};
            push_voxel_face(out, f, n, t, kFaceBack);
            ++faces;
        }
        if (!m.solid(v.x - 1, v.y, v.z)) {
            const float f[4][3] = {{wx, wy, wz}, {wx, wy, ez}, {wx, ey, ez}, {wx, ey, wz}};
            const float n[3] = {-1, 0, 0};
            push_voxel_face(out, f, n, t, kFaceLeft);
            ++faces;
        }
        if (!m.solid(v.x + 1, v.y, v.z)) {
            const float f[4][3] = {{ex, wy, ez}, {ex, wy, wz}, {ex, ey, wz}, {ex, ey, ez}};
            const float n[3] = {1, 0, 0};
            push_voxel_face(out, f, n, t, kFaceRight);
            ++faces;
        }
    }
    return faces;
}

// The other two paints: the model carries its own colours, or the cell's four by index. Used where
// a shape does not line up with the tile's pixels and its shading has to be authored.
int emit_model(std::vector<ModelVertex>& out, const VoxModel& m, float x0, float z0, int cells_w,
               int cells_h, const ShapeSpec& spec, const float* game_colours, int& out_of_range) {
    constexpr float kV = 1.0f / kVoxelsPerCell;   // one model voxel, in world units
    const float scale_y = spec.height > 0.0f ? spec.height / m.cells_y() : 1.0f;
    const float ox = x0 + (static_cast<float>(cells_w) - m.cells_x()) * 0.5f;
    const float oz = z0 + (static_cast<float>(cells_h) - m.cells_z()) * 0.5f;
    int faces = 0;
    for (const auto& v : m.voxels) {
        std::uint32_t rgba = m.palette[v.colour];
        if (game_colours) {
            if (v.colour >= 1 && v.colour <= 4) {
                const float* c = game_colours + (v.colour - 1) * 3;
                rgba = 0xFF000000u | static_cast<std::uint32_t>(c[0] * 255.0f + 0.5f) |
                       static_cast<std::uint32_t>(c[1] * 255.0f + 0.5f) << 8 |
                       static_cast<std::uint32_t>(c[2] * 255.0f + 0.5f) << 16;
            } else {
                // Counted and reported by the caller, never quietly drawn in the file's own colour:
                // a model half in the game's palette and half in its own reads as a shading bug.
                ++out_of_range;
                continue;
            }
        }
        if ((rgba >> 24) == 0) continue;   // fully transparent palette entry: nothing to draw

        // File axes to world axes: x stays, the file's z is up, and the file's y runs away from the
        // editor's camera, which is -z here. See the header.
        const float wx = ox + v.x * kV;
        const float wy = spec.lift + v.z * kV * scale_y;
        const float wz = oz + (m.size_y - 1 - v.y) * kV;
        const float ex = wx + kV, ey = wy + kV * scale_y, ez = wz + kV;

        if (!m.solid(v.x, v.y, v.z + 1)) {
            const float f[4][3] = {{wx, ey, wz}, {wx, ey, ez}, {ex, ey, ez}, {ex, ey, wz}};
            const float n[3] = {0, 1, 0};
            push_model_face(out, f, n, rgba, 1.0f);
            ++faces;
        }
        if (!m.solid(v.x, v.y, v.z - 1)) {
            const float f[4][3] = {{wx, wy, ez}, {wx, wy, wz}, {ex, wy, wz}, {ex, wy, ez}};
            const float n[3] = {0, -1, 0};
            push_model_face(out, f, n, rgba, kFaceBack);
            ++faces;
        }
        // The file's -y is the world's +z, so an empty voxel BEHIND in the file leaves the face
        // toward the camera exposed.
        if (!m.solid(v.x, v.y - 1, v.z)) {
            const float f[4][3] = {{wx, wy, ez}, {ex, wy, ez}, {ex, ey, ez}, {wx, ey, ez}};
            const float n[3] = {0, 0, 1};
            push_model_face(out, f, n, rgba, kFaceFront);
            ++faces;
        }
        if (!m.solid(v.x, v.y + 1, v.z)) {
            const float f[4][3] = {{ex, wy, wz}, {wx, wy, wz}, {wx, ey, wz}, {ex, ey, wz}};
            const float n[3] = {0, 0, -1};
            push_model_face(out, f, n, rgba, kFaceBack);
            ++faces;
        }
        if (!m.solid(v.x - 1, v.y, v.z)) {
            const float f[4][3] = {{wx, wy, wz}, {wx, wy, ez}, {wx, ey, ez}, {wx, ey, wz}};
            const float n[3] = {-1, 0, 0};
            push_model_face(out, f, n, rgba, kFaceLeft);
            ++faces;
        }
        if (!m.solid(v.x + 1, v.y, v.z)) {
            const float f[4][3] = {{ex, wy, ez}, {ex, wy, wz}, {ex, ey, wz}, {ex, ey, ez}};
            const float n[3] = {1, 0, 0};
            push_model_face(out, f, n, rgba, kFaceRight);
            ++faces;
        }
    }
    return faces;
}

}  // namespace


RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles,
                         std::span<const Metatile> metatiles, std::span<const CellArt> art,
                         const ShapeTable* shapes, int map, const ArtAtlas* assets,
                         std::span<const std::uint8_t> tile_pixels, float ambient_occlusion,
                         const VoxLibrary* models, std::span<const float> bg_palette_rgb) {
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
    const auto art_at = [&](int i) { return have_art ? art[i] : CellArt{}; };

    // The artwork for the ground under cell `i`. Normally the cell's own — but a cell drawn as an
    // object is a picture OF that object, so `floor=$xx` names the room's floor tile instead and
    // this finds a cell that actually uses it and borrows its live artwork. Borrowed, never
    // synthesised: it is the same metatile the game is drawing elsewhere in this same room.
    const auto floor_art = [&](int i) {
        const int want = mesh.cells[i].spec.floor_metatile;
        if (want < 0) return art_at(i);
        for (int k = 0; k < kRoomW * kRoomH; ++k) {
            if (room_tiles[k] == want) return art_at(k);
        }
        lucent::warn("world",
                     "cell {} asks for floor=${:02x} and this room has no such metatile — its own "
                     "picture is on the floor instead",
                     i, want);
        return art_at(i);
    };

    // Pass one: what each cell's authored placement is. A metatile with no entry lies FLAT and is
    // counted — flat is the only fallback that invents nothing, and a cell that should have been
    // standing is then visibly missing rather than quietly guessed into a box.
    for (int i = 0; i < kRoomW * kRoomH; ++i) {
        const std::uint8_t mt = room_tiles[i];
        CellInfo info;
        info.metatile = mt;
        if (const ShapeSpec* spec = shapes ? shapes->find(map, mt) : nullptr) {
            info.spec = *spec;
            info.authored = true;
        } else {
            info.spec = ShapeSpec{};   // flat
            info.authored = false;
        }
        // The ROM's own answer, kept per cell for the tuning report. It never decides the drawing:
        // it is two bits and cannot tell a tree from a cliff, which is why placement is authored.
        if (mt < metatiles.size()) {
            const Metatile& m = metatiles[mt];
            info.rom_class = m.renders_as_floor()       ? RomClass::kWalkable
                             : m.swimmable()    ? RomClass::kWater
                             : m.low_obstacle() ? RomClass::kBlocksLandOnly
                                                : RomClass::kBlocksLandAndAir;
        } else {
            info.rom_class = RomClass::kUndefined;
        }
        mesh.cells[i] = info;
    }

    // Pass two: group cells into OBJECTS. Orthogonally adjacent cells whose authored group matches
    // are one thing — one rock formation, one bed, one run of wall — and stand up as a single
    // picture. A cell with no group is its own object.
    std::array<int, kRoomW * kRoomH> component{};
    component.fill(-1);
    int component_count = 0;
    {
        std::vector<int> stack;
        for (int start = 0; start < kRoomW * kRoomH; ++start) {
            if (component[start] >= 0) continue;
            const std::string& group = mesh.cells[start].spec.group;
            const int id = component_count++;
            component[start] = id;
            if (group.empty()) continue;   // ungrouped cells never merge
            stack.assign(1, start);
            while (!stack.empty()) {
                const int at = stack.back();
                stack.pop_back();
                const int ax = at % kRoomW, ay = at / kRoomW;
                const int steps[4][2] = {{0, 1}, {0, -1}, {-1, 0}, {1, 0}};
                for (const auto& d : steps) {
                    const int nx = ax + d[0], ny = ay + d[1];
                    if (nx < 0 || ny < 0 || nx >= kRoomW || ny >= kRoomH) continue;
                    const int ni = ny * kRoomW + nx;
                    if (component[ni] >= 0) continue;
                    if (mesh.cells[ni].spec.group != group) continue;
                    component[ni] = id;
                    stack.push_back(ni);
                }
            }
        }
    }
    for (int i = 0; i < kRoomW * kRoomH; ++i) mesh.cells[i].object = component[i];

    // Which cells stand up, so ambient occlusion can darken the ground beside them.
    const auto stands = [&](int cx, int cy) {
        if (cx < 0 || cy < 0 || cx >= kRoomW || cy >= kRoomH) return false;
        const Shape s = mesh.cells[cy * kRoomW + cx].spec.shape;
        return s == Shape::kUpright || s == Shape::kCross;
    };

    mesh.vertices.reserve(kRoomW * kRoomH * 40);
    int ground_art_cells = 0, voxel_cells = 0, voxel_columns = 0;
    int model_requests = 0, model_drawn = 0, model_faces = 0;

    // ── the ground ──────────────────────────────────────────────────────────────────────────────
    // Every cell's picture lies flat, including under a standing object: the game draws the object
    // together with the floor it sits on, so the same picture on the ground is what keeps the room
    // reading correctly from above. A hidden cell is the exception — its picture belongs to the
    // object standing next to it and drawing it twice would double the object.
    for (int cy = 0; cy < kRoomH; ++cy) {
        for (int cx = 0; cx < kRoomW; ++cx) {
            const int i = cy * kRoomW + cx;
            const CellInfo& cell = mesh.cells[i];
            if (cell.spec.shape == Shape::kHidden) continue;

            // Ambient occlusion at the cell's nine corner points: a corner darkens by the fraction
            // of the cells touching it that have something standing on them. This is the contact
            // shadow that stops a standing picture looking pasted over the floor.
            std::array<float, 9> ao{};
            for (int jz = 0; jz < 3; ++jz) {
                for (int jx = 0; jx < 3; ++jx) {
                    const int xs = (jx == 0) ? -1 : (jx == 2 ? 1 : 0);
                    const int zs = (jz == 0) ? -1 : (jz == 2 ? 1 : 0);
                    int touching = 0, raised = 0;
                    for (int dx : {0, xs}) {
                        for (int dz : {0, zs}) {
                            ++touching;
                            if (stands(cx + dx, cy + dz)) ++raised;
                            if (dz == 0 && zs == 0) break;
                        }
                        if (dx == 0 && xs == 0) break;
                    }
                    ao[jz * 3 + jx] =
                        1.0f - ambient_occlusion * static_cast<float>(raised) / touching;
                }
            }
            const auto shade_at = [&](float u, float v) {
                const float fu = std::clamp(u, 0.0f, 1.0f) * 2.0f;
                const float fv = std::clamp(v, 0.0f, 1.0f) * 2.0f;
                const int iu = std::min(static_cast<int>(fu), 1);
                const int iv = std::min(static_cast<int>(fv), 1);
                const float tu = fu - iu, tv = fv - iv;
                const float a00 = ao[iv * 3 + iu], a10 = ao[iv * 3 + iu + 1];
                const float a01 = ao[(iv + 1) * 3 + iu], a11 = ao[(iv + 1) * 3 + iu + 1];
                return (a00 * (1 - tu) + a10 * tu) * (1 - tv) + (a01 * (1 - tu) + a11 * tu) * tv;
            };

            const float x0 = static_cast<float>(cx), z0 = static_cast<float>(cy);

            // A HAND-WOVEN MODEL, from its own .vox file. Unlike every other placement this one
            // does not come from the game's artwork at all, which is why it is opt-in per metatile
            // and why an unresolved name falls back to the game's pixels rather than to nothing.
            if (cell.spec.shape == Shape::kModel) {
                const VoxModel* m = models ? models->find(cell.spec.model) : nullptr;
                if (!m) {
                    ++model_requests;
                    // Named and not found. Reported once per cell with the name, and the cell's own
                    // tile is laid flat so the room still reads — a blank square would look like a
                    // hole in the floor rather than like a missing file.
                    lucent::warn("world",
                                 "cell ({},{}) metatile ${:02x} wants model '{}' and it did not "
                                 "load — the game's own tile is lying flat there instead",
                                 cx, cy, cell.metatile, cell.spec.model);
                    push_ground(mesh.vertices, x0, z0, x0 + 1.0f, z0 + 1.0f, cell.spec.lift,
                                art_at(i), [](float, float) { return 1.0f; });
                    continue;
                }
                // The floor the model stands on is still the room's, and EVERY cell of the group
                // draws its own. Laying the cell's tile down is what the voxel placement does with
                // the pixels it does not raise; skipping it left a hole the clear colour showed
                // through, which reads as a hole in the world rather than as an object.
                push_ground(mesh.vertices, x0, z0, x0 + 1.0f, z0 + 1.0f, 0.0f, floor_art(i),
                            shade_at);

                // One model per OBJECT. Grouped cells share a component, and only the first of them
                // in scan order emits — the rest have already contributed their floor. Emitting per
                // cell instead would stack a whole bed on each half of the bed.
                const int id = component[i];
                int min_x = cx, max_x = cx, min_y = cy, max_y = cy, first = i;
                if (!cell.spec.group.empty()) {
                    min_x = kRoomW; max_x = -1; min_y = kRoomH; max_y = -1; first = -1;
                    for (int k = 0; k < kRoomW * kRoomH; ++k) {
                        if (component[k] != id) continue;
                        if (first < 0) first = k;
                        min_x = std::min(min_x, k % kRoomW); max_x = std::max(max_x, k % kRoomW);
                        min_y = std::min(min_y, k / kRoomW); max_y = std::max(max_y, k / kRoomW);
                    }
                }
                if (first != i) continue;   // another cell of this object emits it
                ++model_requests;
                ++model_drawn;
                // The cell's own four colours, for a model that asked to be drawn in them. Which of
                // the cell's four sub-tiles supplies the palette: the first, because a metatile's
                // quadrants share a palette in every room seen so far, and a cell where they did
                // not would be a cell drawn in two palettes at once.
                const int fw = max_x - min_x + 1, fh = max_y - min_y + 1;

                if (cell.spec.paint == ShapeSpec::Paint::kTile) {
                    // The game's own pixels on a hand-woven shape. A voxel column standing over
                    // footprint pixel (px, pz) takes the texel of whichever CELL of the footprint
                    // that pixel falls in — so a model spanning two metatiles is painted by both,
                    // and each part of it carries the artwork the game drew there.
                    if (tile_pixels.empty() || !have_art) {
                        lucent::error("world",
                                      "model '{}' is painted from the game's tiles and neither the "
                                      "tile pixels nor the live tilemap were given — NOTHING is "
                                      "drawn for it",
                                      cell.spec.model);
                        continue;
                    }
                    int unpainted = 0;
                    const auto painter = [&](int px, int pz, Texel& out) {
                        if (px < 0 || pz < 0) return false;
                        const int ccx = min_x + px / 16, ccy = min_y + pz / 16;
                        if (ccx > max_x || ccy > max_y) return false;
                        out = texel_of(art_at(ccy * kRoomW + ccx), tile_pixels, px % 16, pz % 16);
                        return true;
                    };
                    model_faces +=
                        emit_model_tiled(mesh.vertices, *m, static_cast<float>(min_x),
                                         static_cast<float>(min_y), fw, fh, cell.spec, painter,
                                         unpainted);
                    if (unpainted > 0) {
                        // Overhang. Reported rather than filled with a borrowed pixel: a model
                        // wider than the cells it was placed on is a mis-sized model, and painting
                        // the overhang with the nearest edge pixel would hide exactly that.
                        lucent::warn("world",
                                     "model '{}' has {} voxel(s) hanging outside the {}x{} cell "
                                     "footprint it was placed on, so no tile pixel stands above "
                                     "them — those voxels were left out",
                                     cell.spec.model, unpainted, fw, fh);
                    }
                    continue;
                }

                const float* game_colours = nullptr;
                float resolved[12];
                if (cell.spec.paint == ShapeSpec::Paint::kGame) {
                    if (bg_palette_rgb.size() >= 32 * 3) {
                        const int pal = art_at(i).sub[0].palette & 7;
                        for (int k = 0; k < 12; ++k) resolved[k] = bg_palette_rgb[pal * 12 + k];
                        game_colours = resolved;
                    } else {
                        lucent::error("world",
                                      "cell ({},{}) asked for paint=game and no palette was given "
                                      "to the mesh builder — it is drawn in the .vox's own colours, "
                                      "which is NOT what was authored",
                                      cx, cy);
                    }
                }
                int out_of_range = 0;
                model_faces +=
                    emit_model(mesh.model_vertices, *m, static_cast<float>(min_x),
                               static_cast<float>(min_y), fw, fh, cell.spec, game_colours,
                               out_of_range);
                if (out_of_range > 0) {
                    lucent::warn("world",
                                 "model '{}' has {} voxel(s) whose colour is outside the four the "
                                 "game's palette can supply — paint=game draws entries 1..4 only, "
                                 "and those voxels were left out",
                                 cell.spec.model, out_of_range);
                }
                continue;
            }

            // VOXELS: the game's own pixels, standing up as columns.
            if (cell.spec.shape == Shape::kVoxel) {
                if (tile_pixels.empty() || !have_art) {
                    // Refuse rather than draw a flat square where an object should be. A voxel cell
                    // silently falling back to flat is indistinguishable from one authored flat.
                    if (cx == 0 && cy == 0) {
                        lucent::error("world",
                                      "voxel cells need the BG tile pixels and the live tilemap; "
                                      "neither was given, so NOTHING is drawn for them");
                    }
                    continue;
                }
                ++voxel_cells;
                const CellArt& a = art[i];
                const float top = cell.spec.height + cell.spec.lift;
                constexpr float kPx = 1.0f / 16.0f;   // one pixel of a metatile, in world units

                // Whether pixel (px, py) of THIS cell is raised. Reaching into the neighbouring
                // cell is what lets an object spanning several cells present one unbroken side:
                // a face is only drawn where the pixel beside it is genuinely not part of the mass.
                const auto raised = [&](int px, int py) {
                    int ncx = cx, ncy = cy;
                    if (px < 0) { --ncx; px += 16; } else if (px > 15) { ++ncx; px -= 16; }
                    if (py < 0) { --ncy; py += 16; } else if (py > 15) { ++ncy; py -= 16; }
                    if (ncx < 0 || ncy < 0 || ncx >= kRoomW || ncy >= kRoomH) return false;
                    const CellInfo& n = mesh.cells[ncy * kRoomW + ncx];
                    if (n.spec.shape != Shape::kVoxel) return false;
                    // A neighbour standing at a different height does not seal this face.
                    if (n.spec.height != cell.spec.height || n.spec.lift != cell.spec.lift) {
                        return false;
                    }
                    const Texel t = texel_of(art[ncy * kRoomW + ncx], tile_pixels, px, py);
                    return (n.spec.raise_mask >> t.index & 1) != 0;
                };

                for (int py = 0; py < 16; ++py) {
                    for (int px = 0; px < 16; ++px) {
                        const Texel t = texel_of(a, tile_pixels, px, py);
                        const float fx = x0 + px * kPx, fz = z0 + py * kPx;
                        const float gx = fx + kPx, gz = fz + kPx;
                        if ((cell.spec.raise_mask >> t.index & 1) == 0) {
                            // Not part of the object: it is the floor this thing stands on, drawn
                            // flat with its own pixel, so the ground under an object is the game's
                            // own ground.
                            const float base = cell.spec.lift;
                            const float quad[4][3] = {{fx, base, fz}, {fx, base, gz},
                                                      {gx, base, gz}, {gx, base, fz}};
                            const float up[3] = {0, 1, 0};
                            push_voxel_face(mesh.vertices, quad, up, t,
                                            shade_at((px + 0.5f) / 16.0f, (py + 0.5f) / 16.0f));
                            continue;
                        }
                        ++voxel_columns;
                        // The top of the column.
                        const float up[3] = {0, 1, 0};
                        const float lid[4][3] = {{fx, top, fz}, {fx, top, gz},
                                                 {gx, top, gz}, {gx, top, fz}};
                        push_voxel_face(mesh.vertices, lid, up, t, 1.0f);

                        // Sides, only where the column is actually exposed. A face buried inside
                        // the mass is invisible and emitting it would multiply the geometry for
                        // nothing.
                        const float base = cell.spec.lift;
                        if (!raised(px, py + 1)) {
                            const float f[4][3] = {{fx, base, gz}, {gx, base, gz},
                                                   {gx, top, gz}, {fx, top, gz}};
                            const float n[3] = {0, 0, 1};
                            push_voxel_face(mesh.vertices, f, n, t, kFaceFront);
                        }
                        if (!raised(px, py - 1)) {
                            const float f[4][3] = {{gx, base, fz}, {fx, base, fz},
                                                   {fx, top, fz}, {gx, top, fz}};
                            const float n[3] = {0, 0, -1};
                            push_voxel_face(mesh.vertices, f, n, t, kFaceBack);
                        }
                        if (!raised(px - 1, py)) {
                            const float f[4][3] = {{fx, base, fz}, {fx, base, gz},
                                                   {fx, top, gz}, {fx, top, fz}};
                            const float n[3] = {-1, 0, 0};
                            push_voxel_face(mesh.vertices, f, n, t, kFaceLeft);
                        }
                        if (!raised(px + 1, py)) {
                            const float f[4][3] = {{gx, base, gz}, {gx, base, fz},
                                                   {gx, top, fz}, {gx, top, gz}};
                            const float n[3] = {1, 0, 0};
                            push_voxel_face(mesh.vertices, f, n, t, kFaceRight);
                        }
                    }
                }
                continue;
            }

            // Hand-designed ground, if this cell asked for some. A floor drawn for this camera is
            // the largest single surface in the room, so leaving it as 16x16 tiles under hand-drawn
            // walls is the most visible mismatch there is. One asset covers one cell.
            // A flat cell's own art IS its ground; a standing object names its floor separately,
            // because it has floor underneath it either way.
            const std::string& ground_name =
                cell.spec.shape == Shape::kFlat ? cell.spec.art : cell.spec.ground;
            const ArtRect* ground_art =
                (assets && !ground_name.empty()) ? assets->find(ground_name) : nullptr;
            if (ground_art) {
                ++ground_art_cells;
                const float y = cell.spec.lift;
                // A ground asset may cover several cells. Which part of it this cell takes is its
                // position modulo the asset's size, so the floor repeats every few cells instead of
                // showing the same square eighty times.
                const int tiles_x = std::max(1, ground_art->width / kArtCellPixels);
                const int tiles_y = std::max(1, ground_art->height / kArtCellPixels);
                const int sx = ((cx % tiles_x) + tiles_x) % tiles_x;
                const int sz = ((cy % tiles_y) + tiles_y) % tiles_y;
                const float du = (ground_art->u1 - ground_art->u0) / tiles_x;
                const float dv = (ground_art->v1 - ground_art->v0) / tiles_y;
                const float u0 = ground_art->u0 + du * sx, u1 = u0 + du;
                const float v0 = ground_art->v0 + dv * sz, v1 = v0 + dv;
                const ArtVertex quad[4] = {
                    {x0,        y, z0,        u0, v0, shade_at(0, 0)},
                    {x0,        y, z0 + 1.0f, u0, v1, shade_at(0, 1)},
                    {x0 + 1.0f, y, z0 + 1.0f, u1, v1, shade_at(1, 1)},
                    {x0 + 1.0f, y, z0,        u1, v0, shade_at(1, 0)},
                };
                for (const int k : {0, 1, 2, 0, 2, 3}) mesh.art_vertices.push_back(quad[k]);
                continue;
            }
            push_ground(mesh.vertices, x0, z0, x0 + 1.0f, z0 + 1.0f, cell.spec.lift, art_at(i),
                        shade_at);
        }
    }

    // ── the standing pictures, one per OBJECT ───────────────────────────────────────────────────
    // A rectangular object stands as ONE plane carrying its whole picture. A ragged one cannot:
    // its bounding box would take in cells belonging to something else and stand those up as part
    // of it. Those are split into maximal horizontal RUNS instead — a rock formation three cells
    // wide is one three-cell picture, not three separate ones — which is the largest piece of the
    // object that is guaranteed to be entirely its own.
    int ragged = 0, standing_objects = 0, art_requests = 0, art_drawn = 0;
    for (int id = 0; id < component_count; ++id) {
        int min_x = kRoomW, min_y = kRoomH, max_x = -1, max_y = -1, cells = 0, first = -1;
        for (int i = 0; i < kRoomW * kRoomH; ++i) {
            if (component[i] != id) continue;
            const Shape sh = mesh.cells[i].spec.shape;
            if (sh != Shape::kUpright && sh != Shape::kCross) { cells = 0; break; }
            min_x = std::min(min_x, i % kRoomW); max_x = std::max(max_x, i % kRoomW);
            min_y = std::min(min_y, i / kRoomW); max_y = std::max(max_y, i / kRoomW);
            if (first < 0) first = i;
            ++cells;
        }
        if (cells == 0) continue;
        ++standing_objects;

        const int cols = max_x - min_x + 1, rows = max_y - min_y + 1;
        // From a cell that is actually IN the object. The bounding box's own corner need not be:
        // an L-shaped rock formation's corner cell is floor, and reading the spec from there gave
        // every ragged object the floor's placement instead of its own.
        const ShapeSpec& s = mesh.cells[first].spec;
        if (!s.art.empty()) ++art_requests;
        const bool rectangular = cells == cols * rows;
        if (!rectangular) ++ragged;

        // Hand-designed artwork, if this object asked for some and it loaded. Resolved here but
        // emitted inside `emit` below, so a ragged object's artwork follows the same per-run
        // decomposition its tiles would — drawing it across the bounding box instead would stretch
        // it over cells belonging to something else.
        const ArtRect* asset = (assets && !s.art.empty()) ? assets->find(s.art) : nullptr;
        if (asset) ++art_drawn;

        // Which way this object faces. `auto` reads it off the footprint: a run that is wider than
        // it is deep is a thing seen from the front, and a run that is deeper than it is wide is a
        // thing seen from the side — with the visible side being the one the room is on.
        Facing facing = s.facing;
        if (facing == Facing::kAuto) {
            if (cols >= rows) facing = Facing::kCamera;
            else facing = (min_x < kRoomW / 2) ? Facing::kXPlus : Facing::kXMinus;
        }

        const auto emit = [&](int bx, int by, int bw, int bh) {
            if (asset) {
                // One picture drawn for this camera, in place of the game's top-down tiles stood on
                // end. The asset's PIXEL SIZE states its footprint (kArtCellPixels per cell), so its
                // height never depends on how long a run it happens to sit in, and an asset shorter
                // than the run TILES along it. Scaling one drawing to fit instead turned a
                // three-cell rock formation into a single boulder two cells tall.
                const float natural = static_cast<float>(asset->width) / kArtCellPixels;
                const float height = s.height > 0.0f
                                         ? s.height
                                         : static_cast<float>(asset->height) / kArtCellPixels;
                const bool sideways = facing == Facing::kXPlus || facing == Facing::kXMinus;
                const float span = sideways ? static_cast<float>(bh) : static_cast<float>(bw);
                const float shade = 1.0f - ambient_occlusion * 0.25f;
                // Where the plane stands across the object's other axis.
                const float across = sideways ? bx + s.depth * bw : by + s.depth * bh;

                for (float at = 0.0f; at < span - 0.001f; at += natural) {
                    const float piece = std::min(natural, span - at);
                    // A partial tile takes only the matching fraction of the drawing, so the run
                    // ends on a cut rather than on a squashed copy.
                    const float frac = piece / natural;
                    const float u_lo = asset->u0, u_hi = asset->u0 + (asset->u1 - asset->u0) * frac;
                    const float y0 = s.lift, y1 = s.lift + height;
                    ArtVertex quad[4];
                    if (!sideways) {
                        const float a = bx + at, b = a + piece;
                        quad[0] = {a, y1, across, u_lo, asset->v0, shade};
                        quad[1] = {a, y0, across, u_lo, asset->v1, shade};
                        quad[2] = {b, y0, across, u_hi, asset->v1, shade};
                        quad[3] = {b, y1, across, u_hi, asset->v0, shade};
                    } else if (facing == Facing::kXPlus) {
                        // Runs front-to-back with its face toward +x, so the drawing's left edge is
                        // at the far end of the run.
                        const float a = by + at, b = a + piece;
                        quad[0] = {across, y1, a, u_lo, asset->v0, shade};
                        quad[1] = {across, y0, a, u_lo, asset->v1, shade};
                        quad[2] = {across, y0, b, u_hi, asset->v1, shade};
                        quad[3] = {across, y1, b, u_hi, asset->v0, shade};
                    } else {
                        // Facing -x, so the run is read the other way and the drawing is not
                        // mirrored.
                        const float a = by + bh - at, b = a - piece;
                        quad[0] = {across, y1, a, u_lo, asset->v0, shade};
                        quad[1] = {across, y0, a, u_lo, asset->v1, shade};
                        quad[2] = {across, y0, b, u_hi, asset->v1, shade};
                        quad[3] = {across, y1, b, u_hi, asset->v0, shade};
                    }
                    for (const int k : {0, 1, 2, 0, 2, 3}) mesh.art_vertices.push_back(quad[k]);
                }
                return;
            }
            // The block of artwork, laid out in the order the plane reads it: left-to-right across
            // the plane, top-to-bottom down it.
            const bool sideways = facing == Facing::kXPlus || facing == Facing::kXMinus;
            const int pcols = sideways ? bh : bw;
            const int prows = sideways ? bw : bh;
            std::vector<CellArt> block(static_cast<std::size_t>(pcols) * prows);
            for (int r = 0; r < bh; ++r) {
                for (int c = 0; c < bw; ++c) {
                    const int i = (by + r) * kRoomW + bx + c;
                    // Sideways, the plane runs along z, and for a wall facing +x the near end (+z)
                    // is on the plane's right; facing -x it is on the left.
                    const int pc = sideways ? (facing == Facing::kXPlus ? r : bh - 1 - r) : c;
                    const int pr = sideways ? c : r;
                    block[static_cast<std::size_t>(pr) * pcols + pc] = art_at(i);
                }
            }

            // Aspect-correct by default: one cell of artwork is one cell tall, so the picture is
            // neither stretched nor squashed. h= overrides it, per cell-row of artwork.
            const float height = (s.height > 0.0f ? s.height : 1.0f) * prows;
            const float span = static_cast<float>(pcols);
            const float up[3] = {0.0f, height, 0.0f};

            if (sideways) {
                // The plane lies along z at a chosen depth across the object's width.
                const float px = bx + s.depth * bw;
                const float z_lo = static_cast<float>(by), z_hi = static_cast<float>(by + bh);
                const bool plus = facing == Facing::kXPlus;
                const float base[3] = {px, s.lift, plus ? z_lo : z_hi};
                const float right[3] = {0.0f, 0.0f, plus ? (z_hi - z_lo) : (z_lo - z_hi)};
                const float n[3] = {plus ? 1.0f : -1.0f, 0.0f, 0.0f};
                push_standing(mesh.vertices, base, right, up, n, block.data(), pcols, prows,
                              kStandingShade);
                return;
            }

            const float pz = by + s.depth * bh;
            if (s.shape == Shape::kUpright) {
                const float base[3] = {static_cast<float>(bx), s.lift, pz};
                const float right[3] = {span, 0.0f, 0.0f};
                const float n[3] = {0.0f, 0.0f, 1.0f};
                push_standing(mesh.vertices, base, right, up, n, block.data(), pcols, prows,
                              kStandingShade);
            } else {
                // Two planes at right angles, each turned 45 degrees off the camera axis, so the
                // object keeps a silhouette from any direction the camera could take.
                constexpr float kQuarter = 3.14159265f * 0.25f;
                const float cxm = bx + bw * 0.5f, czm = pz;
                for (const float yaw : {kQuarter, -kQuarter}) {
                    const float sn = std::sin(yaw), cs = std::cos(yaw);
                    const float half = span * 0.5f;
                    const float base[3] = {cxm - half * cs, s.lift, czm - half * sn};
                    const float right[3] = {span * cs, 0.0f, span * sn};
                    const float n[3] = {-sn, 0.0f, cs};
                    push_standing(mesh.vertices, base, right, up, n, block.data(), pcols, prows,
                                  kStandingShade);
                }
            }
        };

        if (rectangular) {
            emit(min_x, min_y, cols, rows);
        } else {
            for (int cy = min_y; cy <= max_y; ++cy) {
                int run_start = -1;
                for (int cx = min_x; cx <= max_x + 1; ++cx) {
                    const bool mine = cx <= max_x && component[cy * kRoomW + cx] == id;
                    if (mine && run_start < 0) run_start = cx;
                    if (!mine && run_start >= 0) {
                        emit(run_start, cy, cx - run_start, 1);
                        run_start = -1;
                    }
                }
            }
        }
    }

    int authored = 0;
    for (const auto& c : mesh.cells) if (c.authored) ++authored;
    mesh.authored_cells = authored;
    mesh.unauthored_cells = kRoomW * kRoomH - authored;
    mesh.standing_objects = standing_objects;
    mesh.authored_art_requests = art_requests;
    mesh.authored_art_drawn = art_drawn;
    mesh.ground_art_cells = ground_art_cells;
    mesh.voxel_cells = voxel_cells;
    mesh.voxel_columns = voxel_columns;
    mesh.model_requests = model_requests;
    mesh.model_drawn = model_drawn;
    mesh.model_faces = model_faces;
    if (model_requests > 0) {
        if (model_drawn == model_requests) {
            lucent::info("world", "{} hand-woven model(s) drawn, {} face(s)", model_drawn,
                         model_faces);
        } else {
            lucent::warn("world",
                         "{} of {} hand-woven model(s) drawn ({} face(s)); the rest were named and "
                         "did not load, and are lying flat as the game's own tiles",
                         model_drawn, model_requests, model_faces);
        }
    }
    if (voxel_cells > 0) {
        lucent::info("world", "{} voxel cell(s), {} raised column(s) of the game's own pixels",
                     voxel_cells, voxel_columns);
    }

    // Requested but not drawn means the artwork was named and not found. Those objects fell back
    // to the game's own tiles, which looks like badly drawn art rather than missing art unless it
    // is said out loud.
    if (art_requests > art_drawn) {
        lucent::warn("world",
                     "{} of {} object(s) that asked for hand-designed art did NOT get it and are "
                     "drawing the game's own tiles instead",
                     art_requests - art_drawn, art_requests);
    }
    if (ragged > 0) {
        lucent::info("world",
                     "{} standing object(s) are not a rectangle, so each was stood up as one plane "
                     "per horizontal run rather than as a single picture",
                     ragged);
    }
    if (mesh.unauthored_cells == 0) {
        lucent::info("world",
                     "room mesh: {} vertices, all {} cells authored, {} standing object(s)",
                     mesh.vertices.size(), kRoomW * kRoomH, standing_objects);
    } else {
        // The denominator, always. "Some cells are unauthored" with no count says nothing, and a
        // room that is 78/80 authored must not read like one that is 2/80.
        lucent::warn("world",
                     "room mesh: {} vertices, {} of {} cells authored, {} standing object(s); {} "
                     "cell(s) have no authored placement and are lying FLAT by default",
                     mesh.vertices.size(), authored, kRoomW * kRoomH, standing_objects,
                     mesh.unauthored_cells);
        std::string unauthored;
        int listed = 0;
        for (int i = 0; i < kRoomW * kRoomH && listed < 24; ++i) {
            if (mesh.cells[i].authored) continue;
            // One entry per distinct metatile, not per cell: the author needs the list of lines to
            // write, and forty repeats of the same floor tile is not that list.
            const auto id = std::format("${:02x}", mesh.cells[i].metatile);
            if (unauthored.find(id) != std::string::npos) continue;
            unauthored += (unauthored.empty() ? "" : " ") + id;
            ++listed;
        }
        lucent::warn("world", "  unauthored metatiles on map ${:02x}: {}", map, unauthored);
    }
    return mesh;
}

SpriteBatch build_sprite_batch(std::span<const std::uint8_t> oam, bool tall, bool contact_shadows,
                               const PlayerLocate* player) {
    SpriteBatch batch;
    if (oam.size() < 160) {
        lucent::error("world", "OAM is {} bytes, expected 160 — no sprites built", oam.size());
        return batch;
    }
    const int sprite_h = tall ? 16 : 8;

    // ── which OAM entries are ONE character ─────────────────────────────────────────────────────
    // A character is drawn from several hardware sprites side by side, and giving each its own
    // world position pinned each 8-pixel slice to the floor independently: the slices splayed
    // apart as the camera looked across them, because two billboards at different world positions
    // turn toward the camera about different axes. The same object-based fix as the terrain — one
    // object, one anchor — keeps a character one picture.
    //
    // Entries are grouped by TOUCHING in screen space, which needs nothing but OAM. Matching them
    // to WRAM entity slots would give a stable identity to author against, but it would also make
    // the characters depend on the entity layout being right; this cannot be wrong about what the
    // screen shows, because it reads what the screen is showing.
    struct Entry { int index, x, y; };
    std::vector<Entry> visible;
    for (int i = 0; i < 40; ++i) {
        const int oy = oam[i * 4], ox = oam[i * 4 + 1];
        if (oy == 0 || oy >= 160) continue;          // parked offscreen
        visible.push_back({i, ox, oy});
    }
    batch.oam_entries_seen = static_cast<int>(visible.size());

    std::vector<int> group(visible.size(), -1);
    int group_count = 0;
    for (std::size_t start = 0; start < visible.size(); ++start) {
        if (group[start] >= 0) continue;
        const int id = group_count++;
        std::vector<std::size_t> stack{start};
        group[start] = id;
        while (!stack.empty()) {
            const Entry a = visible[stack.back()];
            stack.pop_back();
            for (std::size_t j = 0; j < visible.size(); ++j) {
                if (group[j] >= 0) continue;
                const Entry b = visible[j];
                // Touching or overlapping, with a pixel of slack: hardware sprites of one
                // character abut exactly, and separate characters standing next to each other are
                // normally further apart than that.
                if (std::abs(a.x - b.x) <= 8 && std::abs(a.y - b.y) <= sprite_h) {
                    group[j] = id;
                    stack.push_back(j);
                }
            }
        }
    }

    // Which group is the player, decided BEFORE anything is emitted so the group can be left out
    // entirely rather than drawn and then hidden. The rule is the one the OAM cross-check already
    // uses: OAM is biased by (+8, +16) from an entity's stored position, and a match within 16 px
    // is a match. Nothing within 16 px means NO match — the nearest group is not adopted, because
    // an unrelated character adopted as the player aims the camera at the wrong thing and looks
    // like a camera bug rather than a matching failure.
    int player_group = -1, player_match = -1;
    if (player) {
        int best = 1000;
        for (std::size_t k = 0; k < visible.size(); ++k) {
            const int d = std::abs(visible[k].x - 8 - player->screen_x) +
                          std::abs(visible[k].y - 16 - player->screen_y);
            if (d < best) {
                best = d;
                player_group = group[k];
            }
        }
        if (best > 16) {
            lucent::warn("world",
                         "no character matches the player at ({},{}) — nearest OAM entry is {} px "
                         "away across {} visible entr(ies) in {} group(s)",
                         player->screen_x, player->screen_y, best, visible.size(), group_count);
            player_group = -1;
        } else {
            player_match = best;
        }
    }

    // Contact shadows go in their own list so every one of them is drawn before any character:
    // they are blended, and a character already in the depth buffer would stop the blend.
    std::vector<SpriteVertex> shadows;

    for (int id = 0; id < group_count; ++id) {
        // The character's anchor: the middle of its width, at the bottom of its lowest sprite —
        // where its feet touch the floor. Every tile of the character is then placed as a camera
        // space OFFSET from this one world point, so the whole picture turns as one.
        int min_x = 255, max_x = -255, max_y = -255;
        for (std::size_t k = 0; k < visible.size(); ++k) {
            if (group[k] != id) continue;
            min_x = std::min(min_x, visible[k].x - 8);
            max_x = std::max(max_x, visible[k].x);
            max_y = std::max(max_y, visible[k].y - 16 + sprite_h);
        }
        // Screen position -> world. A metatile is 16 px and one world unit, and OAM is biased by
        // (+8, +16), so the anchor lands where the character actually stands.
        const float anchor_px = (min_x + max_x) * 0.5f;
        const float wx = anchor_px / 16.0f;
        const float wz = max_y / 16.0f;
        ++batch.characters;

        if (id == player_group) {
            batch.player_found = true;
            batch.player_x = wx;
            batch.player_z = wz;
            batch.player_match_px = player_match;
            // Its shadow goes too: a shadow with nothing above it is a smudge on the floor that
            // follows you around.
            if (player->hide) continue;
        }

        // Touching in screen space is a heuristic, and its failure mode is MERGING: two characters
        // standing shoulder to shoulder abut exactly as one character's own sprites do, and would
        // then share a single anchor and a single shadow. A group wider than any one character in
        // this game says so rather than being quietly accepted, because the picture looks fine
        // either way and only the depth sorting between them goes wrong.
        if (max_x - min_x > 32) {
            ++batch.suspect_groups;
            lucent::warn("world",
                         "character {} spans {} px of screen — wider than one character, so two "
                         "that are touching have probably been merged into one anchor",
                         id, max_x - min_x);
        }

        if (contact_shadows) {
            // Sized to the character rather than fixed, so a big enemy does not get a small
            // creature's shadow. Marked by a negative palette.
            const float rx = std::max(0.18f, (max_x - min_x) / 16.0f * 0.32f);
            const float rz = rx * 0.62f, y = 0.02f;
            const SpriteVertex q[4] = {{wx - rx, y, wz - rz, 0.0f, 0.0f, 0.0f, 0.0f, -1.0f},
                                       {wx + rx, y, wz - rz, 1.0f, 0.0f, 0.0f, 0.0f, -1.0f},
                                       {wx + rx, y, wz + rz, 1.0f, 1.0f, 0.0f, 0.0f, -1.0f},
                                       {wx - rx, y, wz + rz, 0.0f, 1.0f, 0.0f, 0.0f, -1.0f}};
            for (const int k : {0, 1, 2, 0, 2, 3}) shadows.push_back(q[k]);
        }

        for (std::size_t k = 0; k < visible.size(); ++k) {
            if (group[k] != id) continue;
            const int i = visible[k].index;
            const int tile = tall ? (oam[i * 4 + 2] & 0xFE) : oam[i * 4 + 2];
            const std::uint8_t attr = oam[i * 4 + 3];
            const bool flip_x = (attr & 0x20) != 0;
            const bool flip_y = (attr & 0x40) != 0;
            // CGB: attribute bits 0-2 are the OBJ palette, bit 3 the VRAM bank. The atlas stacks
            // the banks, so the bank becomes part of the slot number.
            const float palette = static_cast<float>(attr & 0x07);
            const int bank = (attr & 0x08) ? 256 : 0;

            // This sprite's place WITHIN the character, in world units, measured from the anchor.
            const float off_x = (visible[k].x - 8 - anchor_px) / 16.0f;
            const float foot = (max_y - (visible[k].y - 16 + sprite_h)) / 16.0f;

            // An 8x16 sprite is TWO tiles, n and n+1, and they are consecutive in VRAM — which in
            // a 16-wide atlas puts them side by side, not stacked. Spanning two atlas ROWS drew the
            // tile 16 slots later as the sprite's lower half, which turned characters into garbage.
            // Each half gets its own quad and its own single-tile UVs instead.
            const int halves = tall ? 2 : 1;
            for (int half = 0; half < halves; ++half) {
                // Y-flip swaps which tile is on top as well as flipping within each tile.
                const int slot = bank + tile + (flip_y ? (halves - 1 - half) : half);
                float u0 = (slot % 16) / 16.0f + kHalfTexelU;
                float u1 = u0 + 1.0f / 16.0f - 2.0f * kHalfTexelU;
                float v0 = (slot / 16) / 32.0f + kHalfTexelV;
                float v1 = v0 + 1.0f / 32.0f - 2.0f * kHalfTexelV;
                if (flip_x) std::swap(u0, u1);
                if (flip_y) std::swap(v0, v1);

                // Bottom-up: half 0 is the sprite's TOP half, so it sits higher off the floor.
                const float y_lo = foot + (halves - 1 - half) * 8.0f / 16.0f;
                const float y_hi = y_lo + 8.0f / 16.0f;
                const float x_lo = off_x, x_hi = off_x + 8.0f / 16.0f;

                // Every quad of the character shares the SAME world position and differs only in
                // its camera-space offset, so the shader turns the whole character into one
                // camera-facing picture standing on the floor.
                const SpriteVertex quad[4] = {
                    {wx, 0.0f, wz, u0, v1, x_lo, y_lo, palette},
                    {wx, 0.0f, wz, u1, v1, x_hi, y_lo, palette},
                    {wx, 0.0f, wz, u1, v0, x_hi, y_hi, palette},
                    {wx, 0.0f, wz, u0, v0, x_lo, y_hi, palette},
                };
                for (const int c : {0, 1, 2, 0, 2, 3}) batch.vertices.push_back(quad[c]);
                ++batch.quads;
            }
            lucent::debug("render",
                          "  OAM {:2}: screen ({},{}) tile ${:02x} attr ${:02x} -> character {} at "
                          "({:.2f}, {:.2f}) offset {:+.2f}",
                          i, visible[k].x, visible[k].y, tile, attr, id, wx, wz, off_x);
        }
    }

    batch.vertices.insert(batch.vertices.begin(), shadows.begin(), shadows.end());
    batch.shadow_vertices = static_cast<int>(shadows.size());

    if (batch.oam_entries_seen == 0) {
        lucent::warn("world", "no visible OAM entries — the scene will have NO characters in it");
    } else {
        lucent::info("world",
                     "sprites: {} quads from {} visible OAM entries, grouped into {} character(s)",
                     batch.quads, batch.oam_entries_seen, batch.characters);
        if (player) {
            if (batch.player_found)
                lucent::debug("render", "  player is the character at ({:.2f}, {:.2f}), matched {} px{}",
                              batch.player_x, batch.player_z, batch.player_match_px,
                              player->hide ? ", hidden for first person" : "");
            else
                lucent::debug("render", "  the player was asked for and not found among them");
        }
    }
    return batch;
}

}  // namespace ffa::world
