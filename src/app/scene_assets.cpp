#include "app/scene_assets.h"

#include <algorithm>
#include <cstdlib>
#include <vector>

#include "lucent/log.h"
#include "world/room_patterns.h"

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

bool SceneAssets::load(std::span<const std::uint8_t> rom_image, const fs::path& exe, std::string& error,
                       bool load_inferred_geometry) {
    if (!rom.load(rom_image, error)) return false;
    asset_root = find_asset_root(exe);
    if (asset_root.empty()) {
        error = "cannot find data/diorama from the working directory or executable path";
        return false;
    }
    if (load_inferred_geometry && !cliffs.build(rom, asset_root / "terrain/00.plateau-heights", error)) return false;
    model_dir = asset_root / "voxels";

    const fs::path room_dir = asset_root / "rooms";
    std::string room_error;
    if (!rooms.load(room_dir, asset_root / "terrain", room_error)) return false;

    std::string asset_err;
    if (!models.load(model_dir, required_model_names(), asset_err)) lucent::error("render", "{}", asset_err);
    return true;
}

std::vector<std::string> SceneAssets::required_model_names() const {
    std::vector<std::string> needed_models = rooms.model_names();
    for (const auto& name : world::pattern_model_names()) {
        if (std::find(needed_models.begin(), needed_models.end(), name) == needed_models.end()) {
            needed_models.push_back(name);
        }
    }
    return needed_models;
}

bool SceneAssets::reload_models_if_changed() { return models.reload_if_changed(required_model_names()); }

} // namespace ffa::app
