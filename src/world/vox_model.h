// Hand-woven voxel models, in MagicaVoxel's `.vox` format.
//
// The `voxel` placement extrudes the GAME's own pixels, and that is still the default: it invents
// nothing and its silhouette is the object's real outline. But a Game Boy tile is 16x16 pixels seen
// from directly above, and for some objects that is simply not enough of a description — a chair,
// a signpost, a barrel have a shape the top-down view cannot state. Those get a model woven by
// hand, one voxel at a time, and it lives in its own file.
//
// WHY .vox AND NOT A FORMAT OF OUR OWN. It is what voxel models are actually authored in: MagicaVoxel
// (free, and the standard tool) reads and writes it, so a model can be edited by dragging voxels
// around rather than by typing coordinates. It carries its own 256-colour palette, so a model's
// colours travel with it and nothing has to be matched up by hand at load time. And the format is
// small enough to read honestly — RIFF-style chunks, a size, a voxel list, a palette — which is why
// the reader here is the project's own rather than a dependency, the same call as src/core/png.cpp.
//
// SCALE. One model voxel is 1/16 of a world cell, the same size as one pixel of the game's own
// artwork. So a 16x16x16 model exactly fills one cell and stands one cell tall, and a model's own
// dimensions state its footprint — exactly as an art asset's pixel size does. Nothing is scaled to
// fit: a model too big for its cell hangs over the edge and says so, because silently shrinking it
// would make a mis-authored model look deliberate.
//
// AXES. MagicaVoxel is Z-up with Y going away from the default view; the diorama is Y-up with Z
// coming toward the camera. So model (x, y, z) becomes world (x, z, size_y - 1 - y): what is at the
// back of the model in the editor is at the back of the object in the room.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <map>
#include <span>
#include <string>
#include <vector>

namespace ffa::world {

// How many voxels tall/wide one world cell is. The same 16 the game's own tiles use, on purpose:
// a hand-woven model and an extruded metatile then share a grid and can stand side by side.
inline constexpr int kVoxelsPerCell = 16;

struct VoxModel {
    struct Voxel {
        std::uint8_t x = 0, y = 0, z = 0;   // in the FILE's axes
        std::uint8_t colour = 0;            // palette index 1..255; 0 never appears
    };
    int size_x = 0, size_y = 0, size_z = 0;
    std::vector<Voxel> voxels;
    // Index 0 is unused by the format and left transparent, so a lookup with a stray 0 draws
    // nothing rather than drawing whatever happened to be first.
    std::array<std::uint32_t, 256> palette{};   // 0xAABBGGRR, as read from the file
    // One byte per cell of the model's box, built once at parse time. The mesh is rebuilt every
    // frame and every face asks whether its neighbour is solid, so a linear scan of the voxel list
    // would be the whole frame's cost.
    std::vector<std::uint8_t> occupancy;

    bool empty() const { return voxels.empty(); }
    // Whether a voxel is solid, for face culling. Out of bounds is empty.
    bool solid(int x, int y, int z) const;
    // Footprint and height in world cells, from the model's own dimensions.
    float cells_x() const { return static_cast<float>(size_x) / kVoxelsPerCell; }
    float cells_y() const { return static_cast<float>(size_z) / kVoxelsPerCell; }  // height
    float cells_z() const { return static_cast<float>(size_y) / kVoxelsPerCell; }
};

// Reads one .vox file. Returns false with `error` naming what was wrong — a truncated chunk, a
// missing palette, a model with no voxels. Nothing is guessed: a file with no RGBA chunk is
// REFUSED rather than given MagicaVoxel's default palette, because a model drawn in colours nobody
// chose looks like a model drawn badly.
bool read_vox(const std::filesystem::path& path, VoxModel& out, std::string& error);

// The same, from bytes, so the reader can be tested on a file built in memory.
bool parse_vox(std::span<const std::uint8_t> data, VoxModel& out, std::string& error);

// Every model a room asked for, by name, from a directory of `<name>.vox`. Mirrors ArtAtlas: a name
// that does not resolve is collected and reported, never silently skipped, and the set re-reads
// when a file changes so a model can be edited with the game running.
class VoxLibrary {
 public:
    bool load(const std::filesystem::path& dir, const std::vector<std::string>& names,
              std::string& error);
    bool reload_if_changed(const std::vector<std::string>& names);

    const VoxModel* find(const std::string& name) const;

    // A model from somewhere other than a file. The library is a name-to-model map and nothing
    // about it requires the disk; this is what lets the mesh builder be tested on a model whose
    // exact shape the test chose.
    void insert(const std::string& name, VoxModel model);
    int resolved() const { return static_cast<int>(models_.size()); }
    const std::vector<std::string>& missing() const { return missing_; }
    bool empty() const { return models_.empty(); }

 private:
    std::map<std::string, VoxModel> models_;
    std::map<std::string, std::filesystem::file_time_type> mtimes_;
    std::vector<std::string> missing_;
    std::filesystem::path dir_;
};

// Builds a minimal but VALID .vox image in memory: used by --selftest, which must see the reader
// produce a positive rather than only refuse bad input.
std::vector<std::uint8_t> make_test_vox();

}  // namespace ffa::world
