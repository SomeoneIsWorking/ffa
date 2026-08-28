// One spatial unit for every authored 3D surface and native movement rule.
#pragma once

namespace ffa::world {

// A Game Boy metatile is 16 source pixels wide. Making one world voxel one source pixel gives
// authored terrain, MagicaVoxel models, player movement, and ROM artwork a single exact lattice.
inline constexpr int kVoxelsPerCell    = 16;
inline constexpr float kWorldVoxelSize = 1.0f / static_cast<float>(kVoxelsPerCell);

} // namespace ffa::world
