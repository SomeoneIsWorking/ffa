// Common geometry contract consumed by the guest-independent native FFA session.
#pragma once

#include <cstdint>
#include <optional>

namespace ffa::world {

inline constexpr std::uint32_t kNativeFloorMask = 0x7;
inline constexpr std::uint32_t kNativeWallMask  = 0x1a;

struct NativeWorldRoom {
    std::uint16_t x = 0;
    std::uint16_t y = 0;
};

class NativeWorldGeometry {
  public:
    virtual ~NativeWorldGeometry() = default;

    virtual std::uint32_t map_index() const                                                        = 0;
    virtual std::optional<NativeWorldRoom> room_coordinates_at(float world_x, float world_z) const = 0;
    virtual std::optional<float> floor_below(float world_x, float world_z, float max_y,
                                             std::uint32_t mask = kNativeFloorMask) const          = 0;
    virtual bool blocked_xz(float x0, float z0, float x1, float z1, float y, float height,
                            std::uint32_t mask = kNativeWallMask) const                            = 0;
};

} // namespace ffa::world
