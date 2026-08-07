#include "world/art_assets.h"

#include <algorithm>
#include <format>

#include "core/png.h"
#include "lucent/log.h"

namespace ffa::world {

bool ArtAtlas::load(const std::filesystem::path& dir, const std::vector<std::string>& names,
                    std::string& error) {
    rects_.clear();
    missing_.clear();
    mtimes_.clear();
    pixels_.clear();
    width_ = height_ = 0;
    dir_ = dir;

    if (names.empty()) return true;   // nothing asked for is not a failure

    // Load first, pack second: the packer needs every image's size before it can place any.
    struct Loaded { std::string name; Image image; };
    std::vector<Loaded> loaded;
    for (const auto& name : names) {
        const auto path = dir / (name + ".png");
        Image image;
        std::string why;
        if (!read_png(path, image, why)) {
            // Collected, not fatal. One asset that will not load must not blank the others, but it
            // must be named — an object drawing the game's tiles because its artwork failed to load
            // looks exactly like an object nobody has drawn artwork for yet.
            missing_.push_back(std::format("{} ({})", name, why));
            continue;
        }
        std::error_code ec;
        mtimes_[name] = std::filesystem::last_write_time(path, ec);
        loaded.push_back({name, std::move(image)});
    }
    if (loaded.empty()) {
        if (!missing_.empty()) {
            error = std::format("none of the {} requested art asset(s) loaded", names.size());
            return false;
        }
        return true;
    }

    // Shelf packing, tallest first. The set is small and the atlas is built once per change, so
    // there is nothing to gain from anything cleverer.
    std::sort(loaded.begin(), loaded.end(), [](const Loaded& a, const Loaded& b) {
        return a.image.height > b.image.height;
    });
    int atlas_w = 256;
    for (const auto& l : loaded) atlas_w = std::max(atlas_w, l.image.width);

    struct Placement { std::size_t index; int x, y; };
    std::vector<Placement> placed;
    int pen_x = 0, pen_y = 0, shelf_h = 0;
    for (std::size_t i = 0; i < loaded.size(); ++i) {
        const Image& img = loaded[i].image;
        if (pen_x + img.width > atlas_w) { pen_x = 0; pen_y += shelf_h; shelf_h = 0; }
        placed.push_back({i, pen_x, pen_y});
        pen_x += img.width;
        shelf_h = std::max(shelf_h, img.height);
    }
    const int atlas_h = pen_y + shelf_h;

    pixels_.assign(static_cast<std::size_t>(atlas_w) * atlas_h, 0u);
    width_ = atlas_w;
    height_ = atlas_h;
    for (const auto& p : placed) {
        const Loaded& l = loaded[p.index];
        for (int y = 0; y < l.image.height; ++y) {
            for (int x = 0; x < l.image.width; ++x) {
                pixels_[static_cast<std::size_t>(p.y + y) * atlas_w + p.x + x] =
                    l.image.pixels[static_cast<std::size_t>(y) * l.image.width + x];
            }
        }
        // Half-texel inset, so linear sampling at an edge cannot pull in the neighbour packed
        // beside it — the same seam that had to be fixed on the tile atlas.
        ArtRect r;
        r.width = l.image.width;
        r.height = l.image.height;
        r.u0 = (p.x + 0.5f) / atlas_w;
        r.u1 = (p.x + l.image.width - 0.5f) / atlas_w;
        r.v0 = (p.y + 0.5f) / atlas_h;
        r.v1 = (p.y + l.image.height - 0.5f) / atlas_h;
        rects_[l.name] = r;
    }

    if (missing_.empty()) {
        lucent::info("world", "art assets: {} of {} resolved into a {}x{} atlas", rects_.size(),
                     names.size(), atlas_w, atlas_h);
    } else {
        std::string list;
        for (const auto& m : missing_) list += (list.empty() ? "" : "; ") + m;
        lucent::warn("world",
                     "art assets: {} of {} resolved into a {}x{} atlas — DID NOT LOAD: {}. Those "
                     "objects are drawing the game's own tiles instead",
                     rects_.size(), names.size(), atlas_w, atlas_h, list);
    }
    return true;
}

bool ArtAtlas::reload_if_changed(const std::vector<std::string>& names) {
    bool changed = names.size() != mtimes_.size() + missing_.size();
    if (!changed) {
        for (const auto& [name, was] : mtimes_) {
            std::error_code ec;
            const auto now = std::filesystem::last_write_time(dir_ / (name + ".png"), ec);
            if (ec || now != was) { changed = true; break; }
        }
    }
    if (!changed) return false;
    std::string error;
    if (!load(dir_, names, error)) lucent::error("world", "art atlas reload failed: {}", error);
    return true;
}

const ArtRect* ArtAtlas::find(const std::string& name) const {
    const auto it = rects_.find(name);
    return it == rects_.end() ? nullptr : &it->second;
}

}  // namespace ffa::world
