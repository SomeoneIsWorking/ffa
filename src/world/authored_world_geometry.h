// Hand-authored native world surfaces for the FFA remake.
#pragma once

#include <cstdint>
#include <optional>

#include "world/native_world_geometry.h"
#include "world/terrain_layout.h"

namespace ffa::world {

class AuthoredWorldGeometry final : public NativeWorldGeometry {
  public:
    AuthoredWorldGeometry(int map, std::uint32_t width, std::uint32_t height, TerrainLayoutLibrary layouts);

    std::uint32_t map_index() const override { return map_; }
    std::uint32_t width() const { return width_; }
    std::uint32_t height() const { return height_; }
    int authored_layout_count() const { return layouts_.layout_count(); }

    std::optional<NativeWorldRoom> room_coordinates_at(float world_x, float world_z) const override;
    std::optional<float> floor_below(float world_x, float world_z, float max_y,
                                     std::uint32_t mask = kNativeFloorMask) const override;
    bool blocked_xz(float x0, float z0, float x1, float z1, float y, float height,
                    std::uint32_t mask = kNativeWallMask) const override;

    TerrainPoint project(float world_x, float world_z) const;

  private:
    const TerrainLayout* layout_at(float world_x, float world_z) const;
    std::optional<float> authored_floor(float world_x, float world_z, float max_y) const;

    std::uint32_t map_    = 0;
    std::uint32_t width_  = 0;
    std::uint32_t height_ = 0;
    TerrainLayoutLibrary layouts_;
};

} // namespace ffa::world
