#include "app/native_player_presentation.h"

#include <algorithm>
#include <cmath>
#include <format>

#include "core/dmg_palette.h"

namespace ffa::app {
namespace {

// Binary-grounded addresses from the byte-identical FFA disassembly. Bank 1 happens to map to the
// same file offsets; gfxPlayer lives at bank 8:$5a40.
constexpr std::size_t kMetaspriteTable = 0x4752;
constexpr std::size_t kTileOrderTable  = 0x475e;
constexpr std::size_t kPlayerGraphics  = 8 * 0x4000 + (0x5a40 - 0x4000);
constexpr std::size_t kTileBytes       = 16;

int direction_index(game::NativeFacing facing) {
    switch (facing) {
    case game::NativeFacing::kEast: return 0;
    case game::NativeFacing::kWest: return 1;
    case game::NativeFacing::kNorth: return 2;
    case game::NativeFacing::kSouth: return 3;
    }
    return 3;
}

void set_dmg_palette(render::SpritePalettePresentation& palette) {
    // FFA's LCD initialization writes $d0 to both OBP registers (bank00:$2061-$206a). Until native
    // equipment/status state owns DX palette selection, use that exact base-game presentation.
    constexpr std::uint8_t kInitialObjMapping = 0xd0;
    const std::array<float, 12> colours       = core::dmg_palette_rgb(kInitialObjMapping);
    for (int bank = 0; bank < 8; ++bank) {
        std::copy(colours.begin(), colours.end(), palette.static_rgb.begin() + bank * 12);
    }
}

} // namespace

bool NativePlayerPresentation::create(std::span<const std::uint8_t> base_rom, NativePlayerPresentation& out,
                                      std::string& error) {
    constexpr std::size_t kRequiredEnd = kPlayerGraphics + 0xcc * kTileBytes;
    if (base_rom.size() < kRequiredEnd) {
        error = std::format("FFA image is {} bytes; player tables need at least {}", base_rom.size(), kRequiredEnd);
        return false;
    }
    out               = NativePlayerPresentation{};
    out.rom_          = base_rom;
    out.actor_.slot   = 4;
    out.actor_.player = true;
    set_dmg_palette(out.palette_);
    return true;
}

void NativePlayerPresentation::decode_tile(std::uint8_t source_tile, std::uint8_t destination_tile) {
    const std::size_t source = kPlayerGraphics + static_cast<std::size_t>(source_tile) * kTileBytes;
    const int tile_x         = destination_tile % 16;
    const int tile_y         = destination_tile / 16;
    for (int y = 0; y < 8; ++y) {
        const std::uint8_t low  = rom_[source + static_cast<std::size_t>(y) * 2];
        const std::uint8_t high = rom_[source + static_cast<std::size_t>(y) * 2 + 1];
        for (int x = 0; x < 8; ++x) {
            const int bit = 7 - x;
            atlas_[(tile_y * 8 + y) * kAtlasWidth + tile_x * 8 + x] =
                static_cast<std::uint8_t>(((high >> bit) & 1U) * 2U + ((low >> bit) & 1U));
        }
    }
}

bool NativePlayerPresentation::load_pose(game::NativeFacing facing, bool walking, std::string& error) {
    const int direction          = direction_index(facing);
    const std::uint8_t animation = static_cast<std::uint8_t>(direction * 4 + (walking ? 0x10 : 0));
    const std::size_t order      = kTileOrderTable + ((animation & 3U) << 8U) + (animation & 0xfcU);
    for (std::uint8_t destination = 0; destination < 4; ++destination) {
        const std::uint8_t source_tile = rom_[order + destination];
        if (source_tile == 0xffU) {
            error = std::format("base player pose ${:02x} unexpectedly suppresses tile {}", animation, destination);
            return false;
        }
        decode_tile(source_tile, destination);
    }

    const std::size_t metasprite = kMetaspriteTable + static_cast<std::size_t>(direction) * 3;
    actor_.attr_left             = rom_[metasprite];
    actor_.attr_right            = rom_[metasprite];
    actor_.tile_left             = rom_[metasprite + 1];
    actor_.tile_right            = rom_[metasprite + 2];
    loaded_facing_               = facing;
    loaded_walking_              = walking;
    loaded_                      = true;
    ++revision_;
    return true;
}

std::optional<world::SpriteBatch> NativePlayerPresentation::build(const game::NativePlayerState& player,
                                                                  std::string& error) {
    return build(player, world::TerrainPoint{.x = player.position.x, .y = player.position.y, .z = player.position.z},
                 error);
}

std::optional<world::SpriteBatch> NativePlayerPresentation::build(const game::NativePlayerState& player,
                                                                  const world::TerrainPoint& anchor,
                                                                  std::string& error) {
    const int pixel_x = static_cast<int>(std::lround(player.position.x * 16.0f));
    const int pixel_z = static_cast<int>(std::lround(player.position.z * 16.0f));
    const int sum     = pixel_x + pixel_z;
    const bool step   = player.walking && ((((sum * 2) ^ sum) & 0x04) != 0);
    if (!loaded_ || player.facing != loaded_facing_ || step != loaded_walking_) {
        if (!load_pose(player.facing, step, error)) return std::nullopt;
    }
    actor_.foot_x         = pixel_x;
    actor_.foot_y         = pixel_z;
    actor_.world_position = anchor;
    return world::build_actor_sprite_batch(std::span<const world::ActorSprite>(&actor_, 1), true, nullptr);
}

} // namespace ffa::app
