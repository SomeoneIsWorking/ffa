// Exact, private AoM world geometry imported from the user's game archive.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <optional>
#include <span>
#include <vector>

#include "world/native_world_geometry.h"

namespace ffa::world {

struct AomWorldPoint {
    float x = 0.0f;
    float y = 0.0f;
    float z = 0.0f;

    bool operator==(const AomWorldPoint&) const = default;
};

struct AomVisualTriangle {
    std::array<AomWorldPoint, 3> points;
};

struct AomCollisionTriangle {
    std::array<AomWorldPoint, 3> points;
    std::uint32_t mask = 0;
};

struct AomWorldRoom {
    std::uint16_t x               = 0;
    std::uint16_t y               = 0;
    std::uint32_t visual_first    = 0;
    std::uint32_t visual_count    = 0;
    std::uint32_t collision_first = 0;
    std::uint32_t collision_count = 0;
};

class AomWorldGeometry final : public NativeWorldGeometry {
  public:
    static constexpr float kRoomWidth         = 10.0f;
    static constexpr float kRoomDepth         = 8.0f;
    static constexpr std::uint32_t kFloorMask = 0x7;
    static constexpr std::uint32_t kWallMask  = 0x1a;

    static AomWorldGeometry load(const std::filesystem::path& path);

    std::uint32_t map_index() const override { return map_index_; }
    std::uint32_t width() const { return width_; }
    std::uint32_t height() const { return height_; }
    std::span<const std::uint8_t, 32> source_sha256() const { return source_sha256_; }
    std::span<const AomWorldRoom> rooms() const { return rooms_; }
    std::span<const AomVisualTriangle> visual_triangles() const { return visual_triangles_; }
    std::span<const AomCollisionTriangle> collision_triangles() const { return collision_triangles_; }

    const AomWorldRoom* room_at(float world_x, float world_z) const;
    std::optional<NativeWorldRoom> room_coordinates_at(float world_x, float world_z) const override;
    std::span<const AomVisualTriangle> visual_triangles(const AomWorldRoom& room) const;
    std::span<const AomCollisionTriangle> collision_triangles(const AomWorldRoom& room) const;

    // Returns every floor-mask surface under one X/Z point. Selection and traversal policy belong
    // to the native FFA simulation, not to imported geometry.
    std::vector<float> floor_candidates(float world_x, float world_z) const;

    // SiCollisionMesh::GetFloor's query-Y contract: select the highest matching surface at or
    // below max_y. Stacked ledges must not collapse to the globally highest surface.
    std::optional<float> floor_below(float world_x, float world_z, float max_y,
                                     std::uint32_t mask = kFloorMask) const override;

    // Port of AoM's evidenced X/Z collision primitive. Attribute class 1 is mixed, so a candidate
    // blocks only when its geometric surface is steeper than 45 degrees and overlaps the mover's
    // vertical body interval.
    bool blocked_xz(float x0, float z0, float x1, float z1, float y, float height,
                    std::uint32_t mask = kWallMask) const override;

  private:
    std::uint32_t map_index_ = 0;
    std::uint32_t width_     = 0;
    std::uint32_t height_    = 0;
    std::array<std::uint8_t, 32> source_sha256_{};
    std::vector<AomWorldRoom> rooms_;
    std::vector<AomVisualTriangle> visual_triangles_;
    std::vector<AomCollisionTriangle> collision_triangles_;
};

} // namespace ffa::world
