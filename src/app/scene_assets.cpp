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

fs::path find_terrain_topology(const fs::path& asset_root) {
    if (const char* env = std::getenv("FFA_TERRAIN_DIR")) return env;
    fs::path generated = asset_root.parent_path() / "generated" / "terrain";
    std::error_code ec;
    if (fs::is_regular_file(generated / "00-map.terrain", ec)) return generated;
    return asset_root / "terrain";
}

} // namespace

bool SceneAssets::load(std::span<const std::uint8_t> rom_image, const fs::path& exe, std::string& error) {
    if (!rom.load(rom_image, error)) return false;

    const fs::path asset_root = find_asset_root(exe);
    model_dir                 = asset_root / "voxels";

    const fs::path room_dir = asset_root / "rooms";
    std::string room_error;
    if (!rooms.load(room_dir, find_terrain_topology(asset_root), room_error)) {
        lucent::error("render", "{}", room_error);
    }

    std::string asset_err;
    if (!models.load(model_dir, required_model_names(), asset_err)) lucent::error("render", "{}", asset_err);
    const fs::path aom_mesh_dir = asset_root.parent_path() / "generated" / "aom_mesh";
    if (!aom_world.load(aom_mesh_dir, error)) return false;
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
