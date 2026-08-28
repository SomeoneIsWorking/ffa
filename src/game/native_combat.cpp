#include "game/native_combat.h"

#include <array>
#include <cmath>

#include "world/voxel_scale.h"

namespace ffa::game {
namespace {

constexpr std::uint8_t kCollisionClassMask = 0xF0;
constexpr std::uint8_t kFirstNpcObject     = 7;
constexpr std::uint8_t kObjectLimit        = 20;
constexpr std::uint8_t kNpcOverlapPixels   = 16;

constexpr std::array<std::uint8_t, 3> kPlayerAttackClasses     = {0x30, 0x40, 0x50};
constexpr std::array<std::uint8_t, 6> kAttackableTargetClasses = {0x10, 0x20, 0x80, 0x90, 0xA0, 0xB0};

bool contains(const auto& values, std::uint8_t value) {
    for (const std::uint8_t candidate : values) {
        if (candidate == value) return true;
    }
    return false;
}

} // namespace

std::optional<NativeCombatHit> NativeCombat::first_player_attack_hit(const NativeAttackProbe& attack,
                                                                     std::span<const NativeCombatTarget> targets) {
    if (!is_player_or_friendly_attack(attack.collision_flags)) return std::nullopt;

    // bank02:$4244 starts at object 7 and tests through object 19. It compares the candidate ID
    // with the attacking object before doing any position work, so self-collision is excluded.
    for (std::uint8_t object_id = kFirstNpcObject; object_id < kObjectLimit; ++object_id) {
        if (object_id == attack.object_id) continue;
        for (const NativeCombatTarget& target : targets) {
            if (target.object_id != object_id || !is_attackable_target(target.collision_flags)) continue;
            if (!within_source_pixel_range(attack, target)) continue;
            return NativeCombatHit{.target_id = target.object_id};
        }
    }
    return std::nullopt;
}

bool NativeCombat::is_player_or_friendly_attack(std::uint8_t collision_flags) {
    return contains(kPlayerAttackClasses, collision_flags & kCollisionClassMask);
}

bool NativeCombat::is_attackable_target(std::uint8_t collision_flags) {
    // bank01:$5cc6 accepts exactly these six target collision classes before checking range.
    return contains(kAttackableTargetClasses, collision_flags & kCollisionClassMask);
}

bool NativeCombat::within_source_pixel_range(const NativeAttackProbe& attack, const NativeCombatTarget& target) {
    // bank02:$4259-$4275 is the broad phase used before mainCollisionHandling: both object-plane
    // distances must be strictly below 16 source pixels. bank01:$5ce4 then compares the attack
    // range against those same D/E distances inclusively. D/E are the FFA object's Y/X plane
    // coordinates, so native z is the source Y axis; native elevation is not part of this Game
    // Boy collision predicate.
    const float x_distance = std::abs(target.position.x - attack.position.x);
    const float z_distance = std::abs(target.position.z - attack.position.z);
    const float overlap    = static_cast<float>(kNpcOverlapPixels) * world::kWorldVoxelSize;
    if (x_distance >= overlap || z_distance >= overlap) return false;

    const float range = static_cast<float>(attack.range_pixels) * world::kWorldVoxelSize;
    return x_distance <= range && z_distance <= range;
}

} // namespace ffa::game
