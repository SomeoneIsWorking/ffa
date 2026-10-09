#include "world/aom_world_geometry.h"

#include <algorithm>
#include <bit>
#include <cmath>
#include <fstream>
#include <limits>
#include <stdexcept>
#include <string>
#include <type_traits>
#include <unordered_set>

namespace ffa::world {
namespace {

constexpr std::array<std::uint8_t, 8> kMagic{'F', 'F', 'A', 'A', 'O', 'M', '3', 'D'};
constexpr std::uint32_t kVersion               = 1;
constexpr std::uint64_t kHeaderSize            = 68;
constexpr std::uint64_t kRoomRecordSize        = 24;
constexpr std::uint64_t kVisualTriangleSize    = 36;
constexpr std::uint64_t kCollisionTriangleSize = 40;
constexpr std::uint32_t kMaximumGridDimension  = 1024;
constexpr std::uint32_t kMaximumTriangleCount  = 50'000'000;

class Reader {
  public:
    explicit Reader(const std::filesystem::path& path) : stream_(path, std::ios::binary) {
        if (!stream_) throw std::runtime_error("cannot open AoM world cache: " + path.string());
    }

    template <typename Integer>
        requires(std::is_integral_v<Integer>)
    Integer integer() {
        std::array<std::uint8_t, sizeof(Integer)> bytes{};
        read(bytes);
        using Unsigned = std::make_unsigned_t<Integer>;
        Unsigned value = 0;
        for (std::size_t index = 0; index < bytes.size(); ++index) {
            value |= static_cast<Unsigned>(bytes[index]) << (index * 8U);
        }
        return static_cast<Integer>(value);
    }

    float floating_point() {
        const std::uint32_t bits = integer<std::uint32_t>();
        return std::bit_cast<float>(bits);
    }

    template <std::size_t Size> void read(std::array<std::uint8_t, Size>& bytes) {
        stream_.read(reinterpret_cast<char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
        if (!stream_) throw std::runtime_error("AoM world cache is truncated");
    }

    void require_eof() {
        char extra = 0;
        if (stream_.read(&extra, 1)) throw std::runtime_error("AoM world cache has trailing bytes");
        if (!stream_.eof()) throw std::runtime_error("failed while reading AoM world cache");
    }

  private:
    std::ifstream stream_;
};

std::uint64_t checked_product(std::uint64_t left, std::uint64_t right, const char* label) {
    if (right != 0 && left > std::numeric_limits<std::uint64_t>::max() / right) {
        throw std::runtime_error(std::string("AoM world cache ") + label + " overflows");
    }
    return left * right;
}

AomWorldPoint read_point(Reader& reader) {
    const AomWorldPoint point{reader.floating_point(), reader.floating_point(), reader.floating_point()};
    if (!std::isfinite(point.x) || !std::isfinite(point.y) || !std::isfinite(point.z)) {
        throw std::runtime_error("AoM world cache contains a non-finite coordinate");
    }
    return point;
}

float cross_xz(const AomWorldPoint& a, const AomWorldPoint& b, float x, float z) {
    return (b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x);
}

bool contains_xz(const AomCollisionTriangle& triangle, float x, float z) {
    const float ab           = cross_xz(triangle.points[0], triangle.points[1], x, z);
    const float bc           = cross_xz(triangle.points[1], triangle.points[2], x, z);
    const float ca           = cross_xz(triangle.points[2], triangle.points[0], x, z);
    constexpr float kEpsilon = 1.0e-5f;
    return (ab >= -kEpsilon && bc >= -kEpsilon && ca >= -kEpsilon) ||
           (ab <= kEpsilon && bc <= kEpsilon && ca <= kEpsilon);
}

float height_at_xz(const AomCollisionTriangle& triangle, float x, float z) {
    const auto& a           = triangle.points[0];
    const auto& b           = triangle.points[1];
    const auto& c           = triangle.points[2];
    const float denominator = cross_xz(a, b, c.x, c.z);
    const float wa          = cross_xz(b, c, x, z) / denominator;
    const float wb          = cross_xz(c, a, x, z) / denominator;
    return wa * a.y + wb * b.y + (1.0f - wa - wb) * c.y;
}

bool segment_hit(float ax, float az, float bx, float bz, float cx, float cz, float dx, float dz) {
    const auto cross         = [](float ux, float uz, float vx, float vz) { return ux * vz - uz * vx; };
    const float r1           = cross(bx - ax, bz - az, cx - ax, cz - az);
    const float r2           = cross(bx - ax, bz - az, dx - ax, dz - az);
    const float r3           = cross(dx - cx, dz - cz, ax - cx, az - cz);
    const float r4           = cross(dx - cx, dz - cz, bx - cx, bz - cz);
    constexpr float kEpsilon = 1.0e-6f;
    if (std::abs(r1) <= kEpsilon && std::abs(r2) <= kEpsilon && std::abs(r3) <= kEpsilon && std::abs(r4) <= kEpsilon) {
        return false; // motion along a wall is not a crossing
    }
    const auto straddles = [](float left, float right) {
        return std::abs(left) <= kEpsilon || std::abs(right) <= kEpsilon || ((left > 0.0f) != (right > 0.0f));
    };
    return straddles(r1, r2) && straddles(r3, r4);
}

bool steep_surface(const AomCollisionTriangle& triangle) {
    const AomWorldPoint u{triangle.points[1].x - triangle.points[0].x, triangle.points[1].y - triangle.points[0].y,
                          triangle.points[1].z - triangle.points[0].z};
    const AomWorldPoint v{triangle.points[2].x - triangle.points[0].x, triangle.points[2].y - triangle.points[0].y,
                          triangle.points[2].z - triangle.points[0].z};
    const float nx = u.y * v.z - u.z * v.y;
    const float ny = u.z * v.x - u.x * v.z;
    const float nz = u.x * v.y - u.y * v.x;
    return std::abs(ny) < std::hypot(nx, nz);
}

} // namespace

AomWorldGeometry AomWorldGeometry::load(const std::filesystem::path& path) {
    Reader reader(path);
    std::array<std::uint8_t, 8> magic{};
    reader.read(magic);
    if (magic != kMagic) throw std::runtime_error("AoM world cache has the wrong magic");
    if (reader.integer<std::uint32_t>() != kVersion) {
        throw std::runtime_error("AoM world cache version is unsupported");
    }

    AomWorldGeometry result;
    result.map_index_                   = reader.integer<std::uint32_t>();
    result.width_                       = reader.integer<std::uint32_t>();
    result.height_                      = reader.integer<std::uint32_t>();
    const std::uint32_t room_count      = reader.integer<std::uint32_t>();
    const std::uint32_t visual_count    = reader.integer<std::uint32_t>();
    const std::uint32_t collision_count = reader.integer<std::uint32_t>();
    reader.read(result.source_sha256_);

    if (result.width_ == 0 || result.height_ == 0 || result.width_ > kMaximumGridDimension ||
        result.height_ > kMaximumGridDimension || room_count == 0 ||
        room_count > checked_product(result.width_, result.height_, "room count")) {
        throw std::runtime_error("AoM world cache grid is invalid");
    }
    if (visual_count > kMaximumTriangleCount || collision_count > kMaximumTriangleCount) {
        throw std::runtime_error("AoM world cache triangle count is unreasonable");
    }
    const std::uint64_t declared_size = kHeaderSize + checked_product(room_count, kRoomRecordSize, "room table") +
                                        checked_product(visual_count, kVisualTriangleSize, "visual triangles") +
                                        checked_product(collision_count, kCollisionTriangleSize, "collision triangles");
    std::error_code size_error;
    const std::uintmax_t file_size = std::filesystem::file_size(path, size_error);
    if (size_error || declared_size != file_size) {
        throw std::runtime_error("AoM world cache size does not match its declared arrays");
    }

    result.rooms_.reserve(room_count);
    std::unordered_set<std::uint32_t> room_coordinates;
    std::uint32_t expected_visual_first    = 0;
    std::uint32_t expected_collision_first = 0;
    for (std::uint32_t index = 0; index < room_count; ++index) {
        AomWorldRoom room;
        room.x                        = reader.integer<std::uint16_t>();
        room.y                        = reader.integer<std::uint16_t>();
        const std::uint16_t reserved0 = reader.integer<std::uint16_t>();
        const std::uint16_t reserved1 = reader.integer<std::uint16_t>();
        room.visual_first             = reader.integer<std::uint32_t>();
        room.visual_count             = reader.integer<std::uint32_t>();
        room.collision_first          = reader.integer<std::uint32_t>();
        room.collision_count          = reader.integer<std::uint32_t>();
        const std::uint32_t key       = static_cast<std::uint32_t>(room.y) * result.width_ + room.x;
        if (reserved0 != 0 || reserved1 != 0 || room.x >= result.width_ || room.y >= result.height_ ||
            !room_coordinates.insert(key).second || room.visual_first != expected_visual_first ||
            room.collision_first != expected_collision_first) {
            throw std::runtime_error("AoM world cache room table is invalid");
        }
        if (room.visual_count > visual_count - expected_visual_first ||
            room.collision_count > collision_count - expected_collision_first) {
            throw std::runtime_error("AoM world cache room span exceeds its triangle array");
        }
        expected_visual_first += room.visual_count;
        expected_collision_first += room.collision_count;
        result.rooms_.push_back(room);
    }
    if (expected_visual_first != visual_count || expected_collision_first != collision_count) {
        throw std::runtime_error("AoM world cache room spans do not cover its triangle arrays");
    }

    result.visual_triangles_.reserve(visual_count);
    for (std::uint32_t index = 0; index < visual_count; ++index) {
        result.visual_triangles_.push_back({{read_point(reader), read_point(reader), read_point(reader)}});
    }
    result.collision_triangles_.reserve(collision_count);
    for (std::uint32_t index = 0; index < collision_count; ++index) {
        AomCollisionTriangle triangle{{read_point(reader), read_point(reader), read_point(reader)},
                                      reader.integer<std::uint32_t>()};
        result.collision_triangles_.push_back(triangle);
    }
    reader.require_eof();
    return result;
}

const AomWorldRoom* AomWorldGeometry::room_at(float world_x, float world_z) const {
    if (!std::isfinite(world_x) || !std::isfinite(world_z) || world_x < 0.0f || world_z < 0.0f) { return nullptr; }
    const auto room_x = static_cast<std::uint32_t>(world_x / kRoomWidth);
    const auto room_y = static_cast<std::uint32_t>(world_z / kRoomDepth);
    if (room_x >= width_ || room_y >= height_) return nullptr;
    const std::uint32_t key = room_y * width_ + room_x;
    const auto found        = std::find_if(rooms_.begin(), rooms_.end(), [key, this](const AomWorldRoom& room) {
        return static_cast<std::uint32_t>(room.y) * width_ + room.x == key;
    });
    return found == rooms_.end() ? nullptr : &*found;
}

std::optional<NativeWorldRoom> AomWorldGeometry::room_coordinates_at(float world_x, float world_z) const {
    const AomWorldRoom* room = room_at(world_x, world_z);
    if (room == nullptr) return std::nullopt;
    return NativeWorldRoom{room->x, room->y};
}

std::span<const AomVisualTriangle> AomWorldGeometry::visual_triangles(const AomWorldRoom& room) const {
    if (room.visual_first > visual_triangles_.size() ||
        room.visual_count > visual_triangles_.size() - room.visual_first) {
        throw std::invalid_argument("AoM room visual span is outside this world");
    }
    return std::span(visual_triangles_).subspan(room.visual_first, room.visual_count);
}

std::span<const AomCollisionTriangle> AomWorldGeometry::collision_triangles(const AomWorldRoom& room) const {
    if (room.collision_first > collision_triangles_.size() ||
        room.collision_count > collision_triangles_.size() - room.collision_first) {
        throw std::invalid_argument("AoM room collision span is outside this world");
    }
    return std::span(collision_triangles_).subspan(room.collision_first, room.collision_count);
}

std::vector<float> AomWorldGeometry::floor_candidates(float world_x, float world_z) const {
    const AomWorldRoom* room = room_at(world_x, world_z);
    if (room == nullptr) return {};
    std::vector<float> result;
    for (const AomCollisionTriangle& triangle : collision_triangles(*room)) {
        if ((triangle.mask & kFloorMask) == 0U) continue;
        const float denominator =
            cross_xz(triangle.points[0], triangle.points[1], triangle.points[2].x, triangle.points[2].z);
        if (std::abs(denominator) <= 1.0e-7f || !contains_xz(triangle, world_x, world_z)) continue;
        result.push_back(height_at_xz(triangle, world_x, world_z));
    }
    std::ranges::sort(result);
    constexpr float kDuplicateEpsilon = 1.0e-4f;
    result.erase(std::unique(result.begin(), result.end(),
                             [](float left, float right) { return std::abs(left - right) <= kDuplicateEpsilon; }),
                 result.end());
    return result;
}

std::optional<float> AomWorldGeometry::floor_below(float world_x, float world_z, float max_y,
                                                   std::uint32_t mask) const {
    if (!std::isfinite(max_y)) return std::nullopt;
    const AomWorldRoom* room = room_at(world_x, world_z);
    if (room == nullptr) return std::nullopt;
    std::optional<float> best;
    for (const AomCollisionTriangle& triangle : collision_triangles(*room)) {
        if ((triangle.mask & mask) == 0U) continue;
        const float denominator =
            cross_xz(triangle.points[0], triangle.points[1], triangle.points[2].x, triangle.points[2].z);
        if (std::abs(denominator) <= 1.0e-7f || !contains_xz(triangle, world_x, world_z)) continue;
        const float candidate = height_at_xz(triangle, world_x, world_z);
        if (candidate <= max_y && (!best || candidate > *best)) best = candidate;
    }
    return best;
}

bool AomWorldGeometry::blocked_xz(float x0, float z0, float x1, float z1, float y, float height,
                                  std::uint32_t mask) const {
    if (!std::isfinite(x0) || !std::isfinite(z0) || !std::isfinite(x1) || !std::isfinite(z1) || !std::isfinite(y) ||
        !std::isfinite(height) || height < 0.0f) {
        return true;
    }
    const float low_x  = std::min(x0, x1);
    const float high_x = std::max(x0, x1);
    const float low_z  = std::min(z0, z1);
    const float high_z = std::max(z0, z1);
    if (high_x < 0.0f || high_z < 0.0f || low_x >= width_ * kRoomWidth || low_z >= height_ * kRoomDepth) {
        return false;
    }
    const std::uint32_t first_x = static_cast<std::uint32_t>(std::max(0.0f, low_x) / kRoomWidth);
    const std::uint32_t last_x  = std::min(width_ - 1, static_cast<std::uint32_t>(high_x / kRoomWidth));
    const std::uint32_t first_y = static_cast<std::uint32_t>(std::max(0.0f, low_z) / kRoomDepth);
    const std::uint32_t last_y  = std::min(height_ - 1, static_cast<std::uint32_t>(high_z / kRoomDepth));
    for (std::uint32_t room_y = first_y; room_y <= last_y; ++room_y) {
        for (std::uint32_t room_x = first_x; room_x <= last_x; ++room_x) {
            const auto found = std::ranges::find_if(
                rooms_, [=, this](const AomWorldRoom& room) { return room.x == room_x && room.y == room_y; });
            if (found == rooms_.end()) continue;
            for (const AomCollisionTriangle& triangle : collision_triangles(*found)) {
                if ((triangle.mask & mask) == 0U || !steep_surface(triangle)) continue;
                const float triangle_low_y =
                    std::min({triangle.points[0].y, triangle.points[1].y, triangle.points[2].y});
                const float triangle_high_y =
                    std::max({triangle.points[0].y, triangle.points[1].y, triangle.points[2].y});
                if (triangle_high_y < y || triangle_low_y > y + height) continue;
                for (std::size_t edge = 0; edge < triangle.points.size(); ++edge) {
                    const AomWorldPoint& a = triangle.points[edge];
                    const AomWorldPoint& b = triangle.points[(edge + 1) % triangle.points.size()];
                    if (segment_hit(x0, z0, x1, z1, a.x, a.z, b.x, b.z)) return true;
                }
            }
        }
    }
    return false;
}

} // namespace ffa::world
