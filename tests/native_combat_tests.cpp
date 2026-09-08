#include <array>
#include <cmath>
#include <cstdint>
#include <print>
#include <span>
#include <string_view>

#include "game/native_combat.h"
#include "world/voxel_scale.h"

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

bool hit_is(const std::optional<ffa::game::NativeCombatHit>& hit, std::uint8_t id) {
    return hit.has_value() && hit->target_id == id;
}

ffa::game::NativeAttackProbe sword_attack() {
    // attackSwordFrame1 at bank01:$60ff stores collision $48 and wAttackRange=10 at header byte +4.
    return {.object_id = 0, .collision_flags = 0x48, .range_pixels = 10, .position = {.x = 8.0f, .y = 4.0f, .z = 6.0f}};
}

void test_attack_and_target_classes() {
    auto attack              = sword_attack();
    const std::array targets = {
        ffa::game::NativeCombatTarget{
            .object_id = 7, .collision_flags = 0x91, .position = {.x = 8.0f, .y = 99.0f, .z = 6.0f}},
        ffa::game::NativeCombatTarget{
            .object_id = 8, .collision_flags = 0x61, .position = {.x = 8.0f, .y = 99.0f, .z = 6.0f}},
    };
    check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, targets), 7),
          "the ROM's player attack class hits the first eligible NPC class");

    for (const std::uint8_t attack_class : {std::uint8_t{0x30}, std::uint8_t{0x40}, std::uint8_t{0x50}}) {
        attack.collision_flags = static_cast<std::uint8_t>(attack_class | 0x08);
        check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, targets), 7),
              "each player/friendly attack collision class enters the ROM attack path");
    }

    const auto invalid_attack = ffa::game::NativeAttackProbe{
        .object_id = 0, .collision_flags = 0x60, .range_pixels = 10, .position = attack.position};
    check(!ffa::game::NativeCombat::first_player_attack_hit(invalid_attack, targets),
          "an enemy-projectile class cannot enter the player/friendly attack collision path");

    for (const std::uint8_t target_class :
         {std::uint8_t{0x20}, std::uint8_t{0x80}, std::uint8_t{0x90}, std::uint8_t{0xA0}, std::uint8_t{0xB0}}) {
        const std::array eligible = {
            ffa::game::NativeCombatTarget{.object_id       = 7,
                                          .collision_flags = static_cast<std::uint8_t>(target_class | 0x01),
                                          .position        = attack.position}};
        check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, eligible), 7),
              "each ROM attackable target collision class is accepted");
    }

    const std::array non_attackable = {
        ffa::game::NativeCombatTarget{.object_id = 7, .collision_flags = 0x61, .position = attack.position}};
    check(!ffa::game::NativeCombat::first_player_attack_hit(attack, non_attackable),
          "a target outside the handled collision classes is ignored");
    const std::array recovering = {
        ffa::game::NativeCombatTarget{.object_id = 7, .collision_flags = 0x11, .position = attack.position},
        ffa::game::NativeCombatTarget{.object_id = 8, .collision_flags = 0x91, .position = attack.position}};
    check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, recovering), 8),
          "main collision dispatch skips a recovering NPC and reaches the next candidate");
}

void test_inclusive_source_pixel_range() {
    auto attack              = sword_attack();
    const float range        = static_cast<float>(attack.range_pixels) * ffa::world::kWorldVoxelSize;
    const std::array targets = {ffa::game::NativeCombatTarget{
        .object_id       = 7,
        .collision_flags = 0x91,
        .position        = {.x = attack.position.x + range, .y = -20.0f, .z = attack.position.z}}};
    check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, targets), 7),
          "the ROM's range comparison includes the exact source-pixel boundary");

    const std::array too_far = {
        ffa::game::NativeCombatTarget{.object_id       = 7,
                                      .collision_flags = 0x91,
                                      .position        = {.x = attack.position.x + range + ffa::world::kWorldVoxelSize,
                                                          .y = attack.position.y,
                                                          .z = attack.position.z}}};
    check(!ffa::game::NativeCombat::first_player_attack_hit(attack, too_far),
          "one source pixel beyond range is rejected");

    attack.range_pixels               = 16;
    const std::array broad_phase_edge = {
        ffa::game::NativeCombatTarget{.object_id       = 7,
                                      .collision_flags = 0x91,
                                      .position        = {.x = attack.position.x + 16.0f * ffa::world::kWorldVoxelSize,
                                                          .y = attack.position.y,
                                                          .z = attack.position.z}}};
    check(!ffa::game::NativeCombat::first_player_attack_hit(attack, broad_phase_edge),
          "the NPC collision broad phase rejects the exact 16-pixel edge before attack range");

    const std::array diagonal = {ffa::game::NativeCombatTarget{
        .object_id       = 7,
        .collision_flags = 0x91,
        .position        = {.x = attack.position.x + range, .y = 200.0f, .z = attack.position.z - range}}};
    check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, diagonal), 7),
          "range is checked independently on the FFA X and Y plane axes");
}

void test_rom_first_hit_scan_order_and_self_skip() {
    const auto attack        = sword_attack();
    const std::array targets = {
        ffa::game::NativeCombatTarget{.object_id = 9, .collision_flags = 0x91, .position = attack.position},
        ffa::game::NativeCombatTarget{.object_id = 7, .collision_flags = 0x91, .position = attack.position},
        ffa::game::NativeCombatTarget{.object_id = 0, .collision_flags = 0x91, .position = attack.position},
    };
    check(hit_is(ffa::game::NativeCombat::first_player_attack_hit(attack, targets), 7),
          "the resolver uses ROM object-ID order rather than caller span order");

    const auto attack_from_npc_slot = ffa::game::NativeAttackProbe{
        .object_id = 7, .collision_flags = 0x48, .range_pixels = 10, .position = attack.position};
    const std::array only_self = {
        ffa::game::NativeCombatTarget{.object_id = 7, .collision_flags = 0x91, .position = attack.position}};
    check(!ffa::game::NativeCombat::first_player_attack_hit(attack_from_npc_slot, only_self),
          "the attacking object is skipped before collision testing");
}

} // namespace

int main() {
    test_attack_and_target_classes();
    test_inclusive_source_pixel_range();
    test_rom_first_hit_scan_order_and_self_skip();
    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
