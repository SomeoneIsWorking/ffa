// Runtime view of the repository-authored 3D world.
#pragma once

#include <cstdint>
#include <filesystem>
#include <optional>
#include <span>
#include <string>
#include <vector>

#include "app/native_game_session.h"
#include "app/native_reference_palette.h"
#include "app/scene_assets.h"
#include "render/diorama.h"
#include "world/authored_world_geometry.h"

namespace ffa::app {

struct NativeWorldStart {
    float x     = 0.0f;
    float z     = 0.0f;
    float max_y = 0.0f;
};

class NativeAuthoredWorld {
  public:
    static bool create(std::span<const std::uint8_t> base_rom, const std::filesystem::path& executable,
                       NativeAuthoredWorld& out, std::string& error,
                       NativeReferencePaletteMode palette_mode = NativeReferencePaletteMode::kAuthorial);

    const world::AuthoredWorldGeometry& geometry() const { return *geometry_; }
    const NativeWorldStart& start() const { return start_; }

    bool build_chunks(std::uint16_t center_x, std::uint16_t center_y, int radius, const render::Look& look,
                      std::vector<render::WorldChunk>& chunks, std::string& error) const;
    world::TerrainPoint project(const game::NativePosition& position) const;

  private:
    SceneAssets assets_;
    std::optional<world::AuthoredWorldGeometry> geometry_;
    NativeWorldStart start_;
    NativeReferencePaletteMode palette_mode_ = NativeReferencePaletteMode::kAuthorial;
};

} // namespace ffa::app
