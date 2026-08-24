// Surface emission for hand-authored .vox models.
//
// This module owns only the conversion of occupied voxels to exposed faces and the choice of
// surface texel/colour for those faces. It cannot create a voxel; VoxModel remains the sole shape
// authority and the room mesh builder remains responsible for object placement and source art.
#pragma once

#include <cstdint>
#include <functional>
#include <span>
#include <vector>

namespace ffa::world {

struct ModelVertex;
struct ShapeSpec;
struct Vertex;
struct VoxModel;
struct CellArt;

struct ModelTexel {
    float u              = 0.0f;
    float v              = 0.0f;
    std::uint8_t palette = 0;
};

// Pixel (px,py) of one resolved 16x16 metatile, as a stable atlas texel. Model and terrain voxel
// painters share this lookup so flips, tile slots, and palette selection have one owner.
ModelTexel texel_of(const CellArt& art, int px, int py);

// Paint a geometric quad from a rectangular region of resolved metatile art. The region is split
// only where the Game Boy atlas or palette changes, preserving the full source picture without
// changing the caller's geometric silhouette.
int append_textured_art_patch(std::vector<Vertex>& out, const float points[4][3], const float normal[3],
                              std::span<const CellArt> art, int cols, int rows, int pixel_x0, int pixel_y0,
                              int pixel_x1, int pixel_y1, float shade);

enum class ModelPaintSurface : std::uint8_t { kFront, kBack, kLeft, kRight, kTop };

using ModelPainter =
    std::function<bool(int pixel_x, int pixel_z, int voxel_y, ModelPaintSurface surface, ModelTexel& out)>;

int emit_textured_vox_model(std::vector<Vertex>& out, const VoxModel& model, float x, float z, int footprint_width,
                            int footprint_height, const ShapeSpec& spec, const ModelPainter& painter, int& unpainted);

int emit_coloured_vox_model(std::vector<ModelVertex>& out, const VoxModel& model, float x, float z, int footprint_width,
                            int footprint_height, const ShapeSpec& spec, const float* game_colours, int& out_of_range);

} // namespace ffa::world
