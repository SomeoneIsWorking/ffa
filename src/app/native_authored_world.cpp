#include "app/native_authored_world.h"

#include <algorithm>
#include <charconv>
#include <cmath>
#include <format>
#include <fstream>
#include <string_view>

#include "app/rom_room_scene.h"
#include "lucent/log.h"

namespace ffa::app {
namespace {

bool parse_float(std::string_view text, float& value) {
    const auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), value);
    return ec == std::errc{} && end == text.data() + text.size() && std::isfinite(value);
}

bool read_start(const std::filesystem::path& path, NativeWorldStart& start, std::string& error) {
    std::ifstream input(path);
    if (!input) {
        error = "cannot read authored native start " + path.string();
        return false;
    }
    std::string directive;
    std::string x;
    std::string z;
    std::string max_y;
    if (!(input >> directive >> x >> z >> max_y) || directive != "spawn" || !parse_float(x, start.x) ||
        !parse_float(z, start.z) || !parse_float(max_y, start.max_y)) {
        error = path.string() + ": expected 'spawn X Z MAX_Y'";
        return false;
    }
    std::string extra;
    if (input >> extra) {
        error = path.string() + ": unexpected trailing field '" + extra + "'";
        return false;
    }
    return true;
}

} // namespace

bool NativeAuthoredWorld::create(std::span<const std::uint8_t> base_rom, const std::filesystem::path& executable,
                                 NativeAuthoredWorld& out, std::string& error,
                                 NativeReferencePaletteMode palette_mode) {
    NativeAuthoredWorld built;
    if (!built.assets_.load(base_rom, executable, error, false)) return false;
    const world::MapRooms& map = built.assets_.rom.rooms(0);
    if (!map.valid) {
        error = "FFA map $00 has no decoded room grid for the authored native world";
        return false;
    }
    built.geometry_.emplace(0, map.width, map.height, built.assets_.rooms.terrain_layouts());
    if (!read_start(built.assets_.asset_root / "native-start.txt", built.start_, error)) return false;
    if (!built.geometry_->room_coordinates_at(built.start_.x, built.start_.z)) {
        error =
            std::format("authored native spawn ({:.3f}, {:.3f}) is outside map $00", built.start_.x, built.start_.z);
        return false;
    }
    built.palette_mode_ = palette_mode;
    lucent::info("world",
                 "authored native world: map $00, {}x{} rooms, {} terrain layout view(s), spawn ({:.3f}, {:.3f})",
                 map.width, map.height, built.geometry_->authored_layout_count(), built.start_.x, built.start_.z);
    out = std::move(built);
    return true;
}

bool NativeAuthoredWorld::build_chunks(std::uint16_t center_x, std::uint16_t center_y, int radius,
                                       const render::Look& look, std::vector<render::WorldChunk>& chunks,
                                       std::string& error) const {
    if (!geometry_ || radius < 0) {
        error = "authored native world is not loaded or has an invalid stream radius";
        return false;
    }
    const int min_x = std::max(0, static_cast<int>(center_x) - radius);
    const int max_x = std::min(static_cast<int>(geometry_->width()) - 1, static_cast<int>(center_x) + radius);
    const int min_y = std::max(0, static_cast<int>(center_y) - radius);
    const int max_y = std::min(static_cast<int>(geometry_->height()) - 1, static_cast<int>(center_y) + radius);
    if (min_x > max_x || min_y > max_y) {
        error = "authored native world stream has no rooms";
        return false;
    }

    // This path intentionally passes an empty embedding library. The authored terrain files own
    // the 3D elevation; FFA's ROM is used only for its room art and presentation tables.
    const world::CliffEmbeddingLibrary no_inferred_geometry;
    const NativeReferencePaletteStyle& palette = native_reference_palette_style(palette_mode_);
    chunks.clear();
    chunks.reserve(static_cast<std::size_t>((max_x - min_x + 1) * (max_y - min_y + 1)));
    for (int room_y = min_y; room_y <= max_y; ++room_y) {
        for (int room_x = min_x; room_x <= max_x; ++room_x) {
            std::string room_error;
            RomRoomScene room =
                build_rom_room_scene(assets_.rom, {}, 0, room_x, room_y, no_inferred_geometry, assets_.rooms,
                                     assets_.models, look, room_error, palette.palette_rgb);
            if (!room.mesh) {
                error = std::format("authored room ({},{}) failed: {}", room_x, room_y, room_error);
                chunks.clear();
                return false;
            }
            chunks.push_back(render::WorldChunk{.mesh        = std::move(room.mesh),
                                                .tile_atlas  = std::move(room.tile_atlas),
                                                .palette_rgb = std::move(room.palette_rgb),
                                                .origin_x    = static_cast<float>(room_x * world::kRoomW),
                                                .origin_z    = static_cast<float>(room_y * world::kRoomH)});
        }
    }
    return true;
}

world::TerrainPoint NativeAuthoredWorld::project(const game::NativePosition& position) const {
    return geometry_->project(position.x, position.z);
}

} // namespace ffa::app
