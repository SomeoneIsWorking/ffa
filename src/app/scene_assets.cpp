#include "app/scene_assets.h"

#include "lucent/log.h"

#include <cstdlib>
#include <vector>

namespace fs = std::filesystem;

namespace ffa::app {
namespace {

// Where the hand-designed artwork lives: beside the placement file that names it.
fs::path asset_dir_for(const world::ShapeTable& shapes, const fs::path& exe, const char* leaf) {
    if (shapes.loaded()) return shapes.path().parent_path() / leaf;
    if (const char* env = std::getenv("FFA_SHAPES")) return fs::path(env).parent_path() / leaf;
    std::error_code ec;
    return fs::absolute(exe, ec).parent_path() / "data" / "diorama" / leaf;
}

}  // namespace

bool find_shape_table(const fs::path& exe, world::ShapeTable& out) {
    constexpr const char* kRelative = "data/diorama/shapes.txt";
    std::vector<fs::path> candidates;
    if (const char* env = std::getenv("FFA_SHAPES")) candidates.emplace_back(env);
    std::error_code ec;
    for (fs::path dir = fs::current_path(ec); !dir.empty(); dir = dir.parent_path()) {
        candidates.push_back(dir / kRelative);
        if (dir == dir.parent_path()) break;
    }
    for (fs::path dir = fs::absolute(exe, ec).parent_path(); !dir.empty();
         dir = dir.parent_path()) {
        candidates.push_back(dir / kRelative);
        if (dir == dir.parent_path()) break;
    }

    for (const auto& path : candidates) {
        if (!fs::exists(path, ec)) {
            lucent::debug("render", "  shape table not at {}", path.string());
            continue;
        }
        std::string error;
        if (out.load(path, error)) return true;
        // Found but unreadable is a hard failure worth shouting about, not a reason to keep
        // looking: the author edited THIS file and needs to know it did not parse.
        lucent::error("render", "{}", error);
        return false;
    }
    lucent::warn("render",
                 "no authored shape table found ({} candidate paths tried, set FFA_SHAPES to point "
                 "at one) — EVERY cell will fall back to the ROM's two passability bits",
                 candidates.size());
    return false;
}

bool SceneAssets::load(std::span<const std::uint8_t> rom_image, const fs::path& exe,
                       std::string& error) {
    if (!rom.load(rom_image, error)) return false;

    find_shape_table(exe, shapes);

    art_dir = asset_dir_for(shapes, exe, "art");
    model_dir = asset_dir_for(shapes, exe, "voxels");

    // An asset that will not load is reported and then left alone: the placement falls back to the
    // game's own tile lying flat, which invents nothing. Returning false here would refuse to draw
    // a room over one bad filename.
    std::string asset_err;
    if (!art.load(art_dir, shapes.art_names(), asset_err)) lucent::error("render", "{}", asset_err);
    if (!models.load(model_dir, shapes.model_names(), asset_err))
        lucent::error("render", "{}", asset_err);
    return true;
}

}  // namespace ffa::app
