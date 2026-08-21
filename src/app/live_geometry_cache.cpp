#include "app/live_geometry_cache.h"

#include <algorithm>

namespace ffa::app {
namespace {

bool same_art(const world::CellArt& left, const world::CellArt& right) {
    for (std::size_t i = 0; i < left.sub.size(); ++i) {
        const auto& a = left.sub[i];
        const auto& b = right.sub[i];
        if (a.tile != b.tile || a.palette != b.palette || a.flip_x != b.flip_x || a.flip_y != b.flip_y) return false;
    }
    return true;
}

template <typename T> bool same_values(std::span<const T> left, const std::vector<T>& right) {
    return left.size() == right.size() && std::equal(left.begin(), left.end(), right.begin());
}

} // namespace

bool LiveGeometryCache::matches(const game::Room& room, std::span<const world::CellArt> art,
                                std::span<const std::uint8_t> tile_atlas, std::span<const float> palette_rgb,
                                float ambient_occlusion) const {
    return mesh_ && room.map == map_ && room.x == room_x_ && room.y == room_y_ && room.tiles == room_tiles_ &&
           ambient_occlusion == ambient_occlusion_ && same_values(tile_atlas, tile_atlas_) &&
           same_values(palette_rgb, palette_rgb_) && art.size() == art_.size() &&
           std::equal(art.begin(), art.end(), art_.begin(), same_art);
}

LiveGeometryCache::Mesh LiveGeometryCache::find(const game::Room& room, std::span<const world::CellArt> art,
                                                std::span<const std::uint8_t> tile_atlas,
                                                std::span<const float> palette_rgb, float ambient_occlusion) const {
    return matches(room, art, tile_atlas, palette_rgb, ambient_occlusion) ? mesh_ : Mesh{};
}

void LiveGeometryCache::store(Mesh mesh, const game::Room& room, std::span<const world::CellArt> art,
                              std::span<const std::uint8_t> tile_atlas, std::span<const float> palette_rgb,
                              float ambient_occlusion) {
    mesh_       = std::move(mesh);
    map_        = room.map;
    room_x_     = room.x;
    room_y_     = room.y;
    room_tiles_ = room.tiles;
    art_.assign(art.begin(), art.end());
    tile_atlas_.assign(tile_atlas.begin(), tile_atlas.end());
    palette_rgb_.assign(palette_rgb.begin(), palette_rgb.end());
    ambient_occlusion_ = ambient_occlusion;
}

void LiveGeometryCache::clear() {
    mesh_.reset();
    art_.clear();
    tile_atlas_.clear();
    palette_rgb_.clear();
}

} // namespace ffa::app
