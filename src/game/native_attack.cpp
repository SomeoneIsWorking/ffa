#include "game/native_attack.h"

namespace ffa::game {
namespace {

constexpr std::uint8_t kAttackButtonMask = NativeAttack::kAButton | NativeAttack::kBButton;

bool is_normal_state(NativeAttackState state) {
    return state == NativeAttackState::kNormal || state == NativeAttackState::kNormalAlternate;
}

} // namespace

NativeAttackTransition NativeAttack::route_input(NativeAttackState state, const NativeAttackInput& input) {
    if (!is_normal_state(state)) { return {.state = state, .dispatch_weapon_or_item = false}; }

    // gameStateNormal branches to .dpad before inspecting A/B when an attack object is still
    // running, and the Moog flag applies the same gate at 01:4a29-$4a2e.
    if (input.attack_objects_active || (input.player_special_flags & kMoogFlag) != 0) {
        return {.state = state, .dispatch_weapon_or_item = false};
    }

    if ((input.newly_pressed_buttons & kAttackButtonMask) == 0) {
        return {.state = state, .dispatch_weapon_or_item = false};
    }

    // The ROM sets wMainGameState to $02 before calling useEquippedWeaponOrItem. Whether that
    // state persists is deliberately deferred to finish_dispatch, where the dispatch result is
    // supplied by its eventual native owner.
    return {.state = NativeAttackState::kAttack, .dispatch_weapon_or_item = true};
}

NativeAttackTransition NativeAttack::finish_dispatch(NativeAttackState state, bool dispatcher_returned_nonzero) {
    if (state != NativeAttackState::kAttack) { return {.state = state, .dispatch_weapon_or_item = false}; }
    return {.state = dispatcher_returned_nonzero ? NativeAttackState::kAttack : NativeAttackState::kNormal,
            .dispatch_weapon_or_item = false};
}

} // namespace ffa::game
