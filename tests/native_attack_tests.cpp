#include <cstdint>
#include <print>
#include <string_view>

#include "game/native_attack.h"

namespace {

int g_checks   = 0;
int g_failures = 0;

void check(bool condition, std::string_view description) {
    ++g_checks;
    if (!condition) {
        ++g_failures;
        std::println("FAIL  {}", description);
    }
}

void test_button_edges_and_gates() {
    using ffa::game::NativeAttack;
    using ffa::game::NativeAttackInput;
    using ffa::game::NativeAttackState;

    const auto route = [](std::uint8_t buttons, bool active = false, std::uint8_t flags = 0) {
        return NativeAttack::route_input(NativeAttackState::kNormal, NativeAttackInput{.newly_pressed_buttons = buttons,
                                                                                       .attack_objects_active = active,
                                                                                       .player_special_flags  = flags});
    };

    check(route(NativeAttack::kAButton).state == NativeAttackState::kAttack &&
              route(NativeAttack::kAButton).dispatch_weapon_or_item,
          "a newly pressed A edge enters the ROM attack dispatch seam");
    check(route(NativeAttack::kBButton).state == NativeAttackState::kAttack &&
              route(NativeAttack::kBButton).dispatch_weapon_or_item,
          "a newly pressed B edge enters the ROM attack dispatch seam");
    check(route(NativeAttack::kAButton | NativeAttack::kBButton).dispatch_weapon_or_item,
          "simultaneous A and B edges produce one dispatch request");
    check(route(0).state == NativeAttackState::kNormal && !route(0).dispatch_weapon_or_item,
          "without a newly pressed A/B edge normal state remains idle");
    check(route(NativeAttack::kAButton, true).state == NativeAttackState::kNormal,
          "an active attack object suppresses a new attack edge");
    check(route(NativeAttack::kAButton, false, NativeAttack::kMoogFlag).state == NativeAttackState::kNormal,
          "the ROM Moog special flag suppresses a new attack edge");
    check(route(NativeAttack::kAButton, false, NativeAttack::kMoogFlag).dispatch_weapon_or_item == false,
          "the suppressed Moog edge does not call the weapon/item dispatcher");
    check(route(1u << 6).state == NativeAttackState::kNormal,
          "non-attack newly pressed buttons do not enter attack state");

    check(NativeAttack::route_input(NativeAttackState::kNormalAlternate,
                                    NativeAttackInput{.newly_pressed_buttons = NativeAttack::kAButton})
              .dispatch_weapon_or_item,
          "the second ROM normal-state value uses the same attack input path");
    check(NativeAttack::route_input(NativeAttackState::kNormalAlternate, NativeAttackInput{}).state ==
              NativeAttackState::kNormalAlternate,
          "an idle alternate normal state is preserved until the ROM dispatches an attack");
}

void test_dispatch_completion() {
    using ffa::game::NativeAttack;
    using ffa::game::NativeAttackState;

    const auto started = NativeAttack::finish_dispatch(NativeAttackState::kAttack, true);
    check(started.state == NativeAttackState::kAttack && !started.dispatch_weapon_or_item,
          "a nonzero weapon/item dispatch return keeps main state $02");

    const auto rejected = NativeAttack::finish_dispatch(NativeAttackState::kAttack, false);
    check(rejected.state == NativeAttackState::kNormal && !rejected.dispatch_weapon_or_item,
          "a zero weapon/item dispatch return returns main state to $00");

    const auto idle = NativeAttack::finish_dispatch(NativeAttackState::kNormal, true);
    check(idle.state == NativeAttackState::kNormal && !idle.dispatch_weapon_or_item,
          "dispatch completion cannot manufacture an attack from normal state");
}

} // namespace

int main() {
    test_button_edges_and_gates();
    test_dispatch_completion();
    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
