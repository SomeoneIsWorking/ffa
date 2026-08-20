#include "app/scene_assets.h"

#include "lucent/log.h"

#include <cstdlib>
#include <vector>

namespace fs = std::filesystem;

namespace ffa::app {
namespace {

fs::path find_asset_root(const fs::path& exe) {
    if (const char* env = std::getenv("FFA_DIORAMA_DIR")) return env;
    std::error_code ec;
    for (fs::path dir = fs::current_path(ec); !dir.empty(); dir = dir.parent_path()) {
        const fs::path candidate = dir / "data/diorama";
        if (fs::is_directory(candidate, ec)) return candidate;
        if (dir == dir.parent_path()) break;
    }
    for (fs::path dir = fs::absolute(exe, ec).parent_path(); !dir.empty(); dir = dir.parent_path()) {
        const fs::path candidate = dir / "data/diorama";
        if (fs::is_directory(candidate, ec)) return candidate;
        if (dir == dir.parent_path()) break;
    }
    return {};
}

} // namespace

bool SceneAssets::load(std::span<const std::uint8_t> rom_image, const fs::path& exe, std::string& error) {
    if (!rom.load(rom_image, error)) return false;

    const fs::path asset_root = find_asset_root(exe);
    model_dir                 = asset_root / "voxels";

    const fs::path room_dir = asset_root / "rooms";
    std::string room_error;
    if (!rooms.load(room_dir, room_error)) lucent::error("render", "{}", room_error);

    // An asset that will not load is reported and then left alone: the placement falls back to the
    // game's own tile lying flat, which invents nothing. Returning false here would refuse to draw
    // a room over one bad filename.
    std::string asset_err;
    if (!models.load(model_dir, rooms.model_names(), asset_err)) lucent::error("render", "{}", asset_err);
    return true;
}

} // namespace ffa::app
