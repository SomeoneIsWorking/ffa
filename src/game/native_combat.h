// FFA-evidenced player/friendly attack collision.
//
// This module deliberately stops at the collision boundary. The ROM's damage path also depends
// on NPC runtime-data pointers, defense, shields, elemental adjustments, and randomness; those are
// not inputs of this seam and must not be fabricated here.
#pragma once

#include <cstdint>
#include <optional>
#include <span>

#include "game/native_simulation.h"

namespace ffa::game {

// Native positions use one world-plan unit per 16 FFA source pixels. Attack range remains an
// explicit source-pixel value because that is the unit stored in each ROM attack-frame record.
struct NativeAttackProbe {
    std::uint8_t object_id       = 0;
    std::uint8_t collision_flags = 0;
    std::uint8_t range_pixels    = 0;
    NativePosition position;
};

// The caller supplies the currently live objects. Their IDs are the semantic object IDs, not
// indices in this span; the resolver applies the ROM's object-ID scan order independently.
struct NativeCombatTarget {
    std::uint8_t object_id       = 0;
    std::uint8_t collision_flags = 0;
    NativePosition position;
};

struct NativeCombatHit {
    std::uint8_t target_id = 0;
};

class NativeCombat final {
  public:
    // Mirrors bank02:$42a5 mainCollisionHandling routing and bank01:$5cc6
    // playerOrFriendlyAttackCollisionHandling. The first eligible target in the ROM's object
    // range is returned because checkNpcsForCollisions stops at the first collision.
    static std::optional<NativeCombatHit> first_player_attack_hit(const NativeAttackProbe& attack,
                                                                  std::span<const NativeCombatTarget> targets);

  private:
    static bool is_player_or_friendly_attack(std::uint8_t collision_flags);
    static bool is_attackable_target(std::uint8_t collision_flags);
    static bool within_source_pixel_range(const NativeAttackProbe& attack, const NativeCombatTarget& target);
};

} // namespace ffa::game
