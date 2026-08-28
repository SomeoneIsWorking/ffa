// FFA player artwork projected into the native 3D session.
#pragma once

#include <array>
#include <cstdint>
#include <optional>
#include <span>
#include <string>

#include "app/native_reference_palette.h"
#include "game/native_simulation.h"
#include "render/sprite_gpu_cache.h"
#include "world/diorama_mesh.h"

namespace ffa::app {

class NativePlayerPresentation {
  public:
    static constexpr int kAtlasWidth  = 128;
    static constexpr int kAtlasHeight = 256;

    // The caller supplies the hash-validated FFA base image. This decoder never reads guest VRAM,
    // OAM, WRAM, or an emulator state.
    static bool create(std::span<const std::uint8_t> base_rom, NativePlayerPresentation& out, std::string& error,
                       NativeReferencePaletteMode palette_mode = NativeReferencePaletteMode::kAuthorial);

    std::optional<world::SpriteBatch> build(const game::NativePlayerState& player, std::string& error);
    std::optional<world::SpriteBatch> build(const game::NativePlayerState& player, const world::TerrainPoint& anchor,
                                            std::string& error);

    std::span<const std::uint8_t> atlas() const { return atlas_; }
    std::uint64_t revision() const { return revision_; }
    const render::SpritePalettePresentation& palette() const { return palette_; }

  private:
    bool load_pose(game::NativeFacing facing, bool walking, std::string& error);
    void decode_tile(std::uint8_t source_tile, std::uint8_t destination_tile);

    std::span<const std::uint8_t> rom_;
    std::array<std::uint8_t, kAtlasWidth * kAtlasHeight> atlas_{};
    render::SpritePalettePresentation palette_;
    world::ActorSprite actor_;
    game::NativeFacing loaded_facing_ = game::NativeFacing::kSouth;
    bool loaded_walking_              = false;
    bool loaded_                      = false;
    std::uint64_t revision_           = 0;
};

} // namespace ffa::app
