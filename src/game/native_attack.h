// FFA-evidenced input routing for the native attack state.
//
// This seam ends at the weapon/item dispatcher. It does not choose equipment, calculate damage,
// advance attack frames, or mutate targets; those operations have separate ROM inputs that are not
// represented by the native movement slice yet.
#pragma once

#include <cstdint>

namespace ffa::game {

enum class NativeAttackState : std::uint8_t {
    kNormal          = 0,
    kNormalAlternate = 1,
    kAttack          = 2,
};

struct NativeAttackInput {
    // These values are the newly-pressed-button byte returned by updateJoypadInput. The native
    // caller supplies a physical-input edge, not a held-button level.
    std::uint8_t newly_pressed_buttons = 0;
    bool attack_objects_active         = false;
    std::uint8_t player_special_flags  = 0;
};

struct NativeAttackTransition {
    NativeAttackState state      = NativeAttackState::kNormal;
    bool dispatch_weapon_or_item = false;
};

class NativeAttack final {
  public:
    // updateJoypadInput uses bit 4 for A and bit 5 for B. gameStateNormal consumes either edge
    // only after its active-attack and special-flag gates have passed.
    static constexpr std::uint8_t kAButton  = 1u << 4;
    static constexpr std::uint8_t kBButton  = 1u << 5;
    static constexpr std::uint8_t kMoogFlag = 1u << 3;

    // Mirrors gameStateNormal's input portion at bank01:$4a16-$4a68. The dispatcher result is
    // intentionally represented separately: useEquippedWeaponOrItem is the next ownership seam.
    static NativeAttackTransition route_input(NativeAttackState state, const NativeAttackInput& input);

    // Mirrors the post-dispatch branch at bank01:$4a5c-$4a68. A nonzero dispatcher return leaves
    // main state $02; a zero return while it is still $02 returns to normal state $00.
    static NativeAttackTransition finish_dispatch(NativeAttackState state, bool dispatcher_returned_nonzero);
};

} // namespace ffa::game
