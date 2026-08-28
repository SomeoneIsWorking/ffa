// Explicit, per-cell diorama authoring plus the terrain library selected by SceneAssets.
//
// A room scene is authoritative for one (map, room-x, room-y). Every non-flat object in it names
// its exact cell and expected metatile. There is deliberately no tile classification, neighbour
// inference or flood fill: an omitted cell stays as the game's flat picture. Map terrain is owned
// separately by TerrainLayoutLibrary and may come from the private generated topology cache.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <map>
#include <optional>
#include <string>
#include <vector>

#include "world/cliff_embedding.h"
#include "world/metatile_shapes.h"
#include "world/rom_data.h"
#include "world/terrain_layout.h"

namespace ffa::world {

struct RoomPlacement {
    std::uint8_t expected_metatile = 0;
    ShapeSpec spec;
};

// A second explicit model at one room cell. The ordinary cell placement still owns the ground or
// supporting structure; this overlays a separately named .vox without baking it into that model.
struct RoomProp : RoomPlacement {
    int cell_x = 0;
    int cell_y = 0;
};

struct RoomScene {
    enum class Source : std::uint8_t {
        kExact,
        kPattern,
    };

    int map       = 0;
    int room_x    = 0;
    int room_y    = 0;
    Source source = Source::kExact;
    std::filesystem::path path;
    std::array<std::optional<RoomPlacement>, kRoomW * kRoomH> cells;
    std::array<std::optional<CliffSurfaceCell>, kRoomW * kRoomH> surfaces;
    std::vector<RoomProp> props;

    const RoomPlacement* find(int cell_x, int cell_y, std::uint8_t actual_metatile) const;
};

class RoomSceneLibrary {
  public:
    // Loads every NN-NN-NN.scene file in `directory`. One malformed file rejects the complete set:
    // a partially loaded room set looks like missing authoring and is not a trustworthy fallback.
    // Terrain is deliberately absent from this overload: it is retained for tests that exercise
    // room placement without installing the product's authored world surfaces.
    bool load(const std::filesystem::path& directory, std::string& error);
    // Explicit diagnostic path for inspecting a terrain hypothesis with committed overlays. The
    // product asset loader does not call this overload.
    bool load(const std::filesystem::path& directory, const std::filesystem::path& terrain_topology_directory,
              std::string& error);

    const RoomScene* find(int map, int room_x, int room_y) const;
    const TerrainLayout* terrain(int map, int room_x, int room_y) const;
    std::vector<std::string> model_names() const;
    int scene_count() const { return static_cast<int>(scenes_.size()); }
    int placement_count() const { return placement_count_; }
    int prop_count() const { return prop_count_; }
    int terrain_count() const { return terrain_.layout_count(); }
    const TerrainLayoutLibrary& terrain_layouts() const { return terrain_; }

  private:
    std::map<std::array<int, 3>, RoomScene> scenes_;
    TerrainLayoutLibrary terrain_;
    int placement_count_ = 0;
    int prop_count_      = 0;
};

} // namespace ffa::world
