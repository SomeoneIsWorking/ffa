#include "world/voxel_surface_mesh.h"

#include <algorithm>
#include <cmath>
#include <cstddef>

#include "world/diorama_mesh.h"

namespace ffa::world {

ModelTexel texel_of(const CellArt& art, int px, int py) {
    const int q             = (py / 8) * 2 + (px / 8);
    const CellArt::Sub& sub = art.sub[static_cast<std::size_t>(q)];
    int lx                  = px % 8;
    int ly                  = py % 8;
    if (sub.flip_x) lx = 7 - lx;
    if (sub.flip_y) ly = 7 - ly;
    const int ax = (sub.tile % kBgAtlasCols) * 8 + lx;
    const int ay = (sub.tile / kBgAtlasCols) * 8 + ly;
    return {.u       = (static_cast<float>(ax) + 0.5f) / static_cast<float>(kBgAtlasCols * 8),
            .v       = (static_cast<float>(ay) + 0.5f) / static_cast<float>(kBgAtlasRows * 8),
            .palette = sub.palette};
}

int append_textured_art_patch(std::vector<Vertex>& out, const float points[4][3], const float normal[3],
                              std::span<const CellArt> art, int cols, int rows, int pixel_x0, int pixel_y0,
                              int pixel_x1, int pixel_y1, float shade) {
    constexpr int kPixelsPerTile = 8;
    const int art_width          = cols * kVoxelsPerCell;
    const int art_height         = rows * kVoxelsPerCell;
    if (cols <= 0 || rows <= 0 || art.size() < static_cast<std::size_t>(cols * rows) || pixel_x0 < 0 || pixel_y0 < 0 ||
        pixel_x1 > art_width || pixel_y1 > art_height || pixel_x0 >= pixel_x1 || pixel_y0 >= pixel_y1) {
        return 0;
    }

    const auto at = [&](float s, float t, float point[3]) {
        for (int axis = 0; axis < 3; ++axis) {
            const float top    = std::lerp(points[0][axis], points[3][axis], s);
            const float bottom = std::lerp(points[1][axis], points[2][axis], s);
            point[axis]        = std::lerp(top, bottom, t);
        }
    };
    const auto texel = [&](int pixel_x, int pixel_y) {
        const int cell_x = pixel_x / kVoxelsPerCell;
        const int cell_y = pixel_y / kVoxelsPerCell;
        return texel_of(art[static_cast<std::size_t>(cell_y * cols + cell_x)], pixel_x % kVoxelsPerCell,
                        pixel_y % kVoxelsPerCell);
    };

    int quads = 0;
    for (int patch_y0 = pixel_y0; patch_y0 < pixel_y1;) {
        const int patch_y1 = std::min(pixel_y1, (patch_y0 / kPixelsPerTile + 1) * kPixelsPerTile);
        for (int patch_x0 = pixel_x0; patch_x0 < pixel_x1;) {
            const int patch_x1 = std::min(pixel_x1, (patch_x0 / kPixelsPerTile + 1) * kPixelsPerTile);
            const float s0     = static_cast<float>(patch_x0 - pixel_x0) / static_cast<float>(pixel_x1 - pixel_x0);
            const float s1     = static_cast<float>(patch_x1 - pixel_x0) / static_cast<float>(pixel_x1 - pixel_x0);
            const float t0     = static_cast<float>(patch_y0 - pixel_y0) / static_cast<float>(pixel_y1 - pixel_y0);
            const float t1     = static_cast<float>(patch_y1 - pixel_y0) / static_cast<float>(pixel_y1 - pixel_y0);
            float patch_points[4][3];
            at(s0, t0, patch_points[0]);
            at(s0, t1, patch_points[1]);
            at(s1, t1, patch_points[2]);
            at(s1, t0, patch_points[3]);
            const ModelTexel patch_texels[4] = {
                texel(patch_x0, patch_y0),
                texel(patch_x0, patch_y1 - 1),
                texel(patch_x1 - 1, patch_y1 - 1),
                texel(patch_x1 - 1, patch_y0),
            };
            for (const int index : {0, 1, 2, 0, 2, 3}) {
                const ModelTexel& sample = patch_texels[index];
                out.push_back({patch_points[index][0], patch_points[index][1], patch_points[index][2], normal[0],
                               normal[1], normal[2], sample.u, sample.v, static_cast<float>(sample.palette), shade});
            }
            ++quads;
            patch_x0 = patch_x1;
        }
        patch_y0 = patch_y1;
    }
    return quads;
}

namespace {

// Gentle directional steps: the Game Boy's four shades already run to near-black, so stronger
// factors turn every authored side into a silhouette.
constexpr float kFaceFront = 0.96f;
constexpr float kFaceBack  = 0.80f;
constexpr float kFaceLeft  = 1.04f;
constexpr float kFaceRight = 0.86f;

void push_textured_face(std::vector<Vertex>& out, const float points[4][3], const float normal[3],
                        const ModelTexel& texel, float shade) {
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        out.push_back({points[i][0], points[i][1], points[i][2], normal[0], normal[1], normal[2], texel.u, texel.v,
                       static_cast<float>(texel.palette), shade});
    }
}

void push_coloured_face(std::vector<ModelVertex>& out, const float points[4][3], const float normal[3],
                        std::uint32_t rgba, float shade) {
    const float r = (rgba & 0xFF) / 255.0f;
    const float g = (rgba >> 8 & 0xFF) / 255.0f;
    const float b = (rgba >> 16 & 0xFF) / 255.0f;
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        out.push_back({points[i][0], points[i][1], points[i][2], normal[0], normal[1], normal[2], r, g, b, shade});
    }
}

struct Bounds {
    float voxel_x;
    float voxel_z;
    float scale_y;
    float origin_x;
    float origin_z;
};

Bounds bounds_for(const VoxModel& model, float x, float z, int footprint_width, int footprint_height,
                  const ShapeSpec& spec) {
    const float width = spec.model_width > 0.0f ? spec.model_width : model.cells_x();
    const float depth = spec.model_depth > 0.0f ? spec.model_depth : model.cells_z();
    return {
        .voxel_x  = width / model.size_x,
        .voxel_z  = depth / model.size_y,
        .scale_y  = spec.height > 0.0f ? spec.height / model.cells_y() : 1.0f,
        .origin_x = x + (static_cast<float>(footprint_width) - width) * 0.5f + spec.offset_x,
        .origin_z = z + (static_cast<float>(footprint_height) - depth) * 0.5f + spec.offset_z,
    };
}

} // namespace

int emit_textured_vox_model(std::vector<Vertex>& out, const VoxModel& model, float x, float z, int footprint_width,
                            int footprint_height, const ShapeSpec& spec, const ModelPainter& painter, int& unpainted) {
    const Bounds bounds      = bounds_for(model, x, z, footprint_width, footprint_height, spec);
    const int pixel_x_offset = static_cast<int>(std::lround((bounds.origin_x - x) * kVoxelsPerCell));
    const int pixel_z_offset = static_cast<int>(std::lround((bounds.origin_z - z) * kVoxelsPerCell));
    int faces                = 0;
    for (const auto& voxel : model.voxels) {
        ModelTexel side;
        const int paint_x =
            pixel_x_offset + static_cast<int>(std::floor((voxel.x + 0.5f) * bounds.voxel_x * kVoxelsPerCell));
        const int paint_z =
            pixel_z_offset +
            static_cast<int>(std::floor((model.size_y - 0.5f - voxel.y) * bounds.voxel_z * kVoxelsPerCell));
        if (!painter(paint_x, paint_z, voxel.z, ModelPaintSurface::kFront, side)) {
            ++unpainted;
            continue;
        }

        const float wx = bounds.origin_x + voxel.x * bounds.voxel_x;
        const float wy = spec.lift + voxel.z / static_cast<float>(kVoxelsPerCell) * bounds.scale_y;
        const float wz = bounds.origin_z + (model.size_y - 1 - voxel.y) * bounds.voxel_z;
        const float ex = wx + bounds.voxel_x;
        const float ey = wy + bounds.scale_y / kVoxelsPerCell;
        const float ez = wz + bounds.voxel_z;

        if (!model.solid(voxel.x, voxel.y, voxel.z + 1)) {
            const float points[4][3] = {{wx, ey, wz}, {wx, ey, ez}, {ex, ey, ez}, {ex, ey, wz}};
            const float normal[3]    = {0, 1, 0};
            ModelTexel top           = side;
            if (painter(paint_x, paint_z, voxel.z, ModelPaintSurface::kTop, top)) {
                push_textured_face(out, points, normal, top, 1.0f);
                ++faces;
            } else {
                ++unpainted;
            }
        }
        if (!model.solid(voxel.x, voxel.y, voxel.z - 1)) {
            const float points[4][3] = {{wx, wy, ez}, {wx, wy, wz}, {ex, wy, wz}, {ex, wy, ez}};
            const float normal[3]    = {0, -1, 0};
            push_textured_face(out, points, normal, side, kFaceBack);
            ++faces;
        }
        if (!model.solid(voxel.x, voxel.y - 1, voxel.z)) {
            const float points[4][3] = {{wx, wy, ez}, {ex, wy, ez}, {ex, ey, ez}, {wx, ey, ez}};
            const float normal[3]    = {0, 0, 1};
            push_textured_face(out, points, normal, side, kFaceFront);
            ++faces;
        }
        if (!model.solid(voxel.x, voxel.y + 1, voxel.z)) {
            const float points[4][3] = {{ex, wy, wz}, {wx, wy, wz}, {wx, ey, wz}, {ex, ey, wz}};
            const float normal[3]    = {0, 0, -1};
            ModelTexel back          = side;
            if (painter(paint_x, paint_z, voxel.z, ModelPaintSurface::kBack, back)) {
                push_textured_face(out, points, normal, back, kFaceBack);
                ++faces;
            } else {
                ++unpainted;
            }
        }
        if (!model.solid(voxel.x - 1, voxel.y, voxel.z)) {
            const float points[4][3] = {{wx, wy, wz}, {wx, wy, ez}, {wx, ey, ez}, {wx, ey, wz}};
            const float normal[3]    = {-1, 0, 0};
            ModelTexel left          = side;
            if (painter(paint_x, paint_z, voxel.z, ModelPaintSurface::kLeft, left)) {
                push_textured_face(out, points, normal, left, kFaceLeft);
                ++faces;
            } else {
                ++unpainted;
            }
        }
        if (!model.solid(voxel.x + 1, voxel.y, voxel.z)) {
            const float points[4][3] = {{ex, wy, ez}, {ex, wy, wz}, {ex, ey, wz}, {ex, ey, ez}};
            const float normal[3]    = {1, 0, 0};
            ModelTexel right         = side;
            if (painter(paint_x, paint_z, voxel.z, ModelPaintSurface::kRight, right)) {
                push_textured_face(out, points, normal, right, kFaceRight);
                ++faces;
            } else {
                ++unpainted;
            }
        }
    }
    return faces;
}

int emit_coloured_vox_model(std::vector<ModelVertex>& out, const VoxModel& model, float x, float z, int footprint_width,
                            int footprint_height, const ShapeSpec& spec, const float* game_colours, int& out_of_range) {
    const Bounds bounds = bounds_for(model, x, z, footprint_width, footprint_height, spec);
    int faces           = 0;
    for (const auto& voxel : model.voxels) {
        std::uint32_t rgba = model.palette[voxel.colour];
        if (game_colours != nullptr) {
            if (voxel.colour < 1 || voxel.colour > 4) {
                ++out_of_range;
                continue;
            }
            const float* colour = game_colours + (voxel.colour - 1) * 3;
            rgba                = 0xFF000000u | static_cast<std::uint32_t>(colour[0] * 255.0f + 0.5f) |
                                  static_cast<std::uint32_t>(colour[1] * 255.0f + 0.5f) << 8 |
                                  static_cast<std::uint32_t>(colour[2] * 255.0f + 0.5f) << 16;
        }
        if ((rgba >> 24) == 0) continue;

        const float wx = bounds.origin_x + voxel.x * bounds.voxel_x;
        const float wy = spec.lift + voxel.z / static_cast<float>(kVoxelsPerCell) * bounds.scale_y;
        const float wz = bounds.origin_z + (model.size_y - 1 - voxel.y) * bounds.voxel_z;
        const float ex = wx + bounds.voxel_x;
        const float ey = wy + bounds.scale_y / kVoxelsPerCell;
        const float ez = wz + bounds.voxel_z;

        if (!model.solid(voxel.x, voxel.y, voxel.z + 1)) {
            const float points[4][3] = {{wx, ey, wz}, {wx, ey, ez}, {ex, ey, ez}, {ex, ey, wz}};
            const float normal[3]    = {0, 1, 0};
            push_coloured_face(out, points, normal, rgba, 1.0f);
            ++faces;
        }
        if (!model.solid(voxel.x, voxel.y, voxel.z - 1)) {
            const float points[4][3] = {{wx, wy, ez}, {wx, wy, wz}, {ex, wy, wz}, {ex, wy, ez}};
            const float normal[3]    = {0, -1, 0};
            push_coloured_face(out, points, normal, rgba, kFaceBack);
            ++faces;
        }
        if (!model.solid(voxel.x, voxel.y - 1, voxel.z)) {
            const float points[4][3] = {{wx, wy, ez}, {ex, wy, ez}, {ex, ey, ez}, {wx, ey, ez}};
            const float normal[3]    = {0, 0, 1};
            push_coloured_face(out, points, normal, rgba, kFaceFront);
            ++faces;
        }
        if (!model.solid(voxel.x, voxel.y + 1, voxel.z)) {
            const float points[4][3] = {{ex, wy, wz}, {wx, wy, wz}, {wx, ey, wz}, {ex, ey, wz}};
            const float normal[3]    = {0, 0, -1};
            push_coloured_face(out, points, normal, rgba, kFaceBack);
            ++faces;
        }
        if (!model.solid(voxel.x - 1, voxel.y, voxel.z)) {
            const float points[4][3] = {{wx, wy, wz}, {wx, wy, ez}, {wx, ey, ez}, {wx, ey, wz}};
            const float normal[3]    = {-1, 0, 0};
            push_coloured_face(out, points, normal, rgba, kFaceLeft);
            ++faces;
        }
        if (!model.solid(voxel.x + 1, voxel.y, voxel.z)) {
            const float points[4][3] = {{ex, wy, ez}, {ex, wy, wz}, {ex, ey, wz}, {ex, ey, ez}};
            const float normal[3]    = {1, 0, 0};
            push_coloured_face(out, points, normal, rgba, kFaceRight);
            ++faces;
        }
    }
    return faces;
}

} // namespace ffa::world
