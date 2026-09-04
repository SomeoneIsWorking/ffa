#include <array>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <ostream>
#include <string>
#include <string_view>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

constexpr std::uint8_t kStone       = 0x04;
constexpr std::uint8_t kMoogle      = 0x08;
constexpr std::uint64_t kStepBudget = 200'000;
constexpr std::string_view kSchema  = "ffa.player-status-consequence/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t setup_moogle          = 0;
    std::uint16_t zero_moogle_dp        = 0;
    std::uint16_t end_moogle            = 0;
    std::uint16_t modified_player_state = 0;
    std::uint16_t load_player_sprite    = 0;
    std::uint16_t game_state_normal     = 0;
    std::uint16_t walk_branch           = 0;
    std::uint16_t update_npcs           = 0;
    std::uint16_t get_sliding           = 0;
    std::uint16_t check_step            = 0;
    std::uint16_t run_attack_objects    = 0;
    std::uint16_t use_equipped          = 0;
    std::uint16_t boundary_collision    = 0;
    std::uint16_t get_player_direction  = 0;
    std::uint16_t get_nearest_tile      = 0;
    std::uint16_t get_tile_attributes   = 0;
    std::uint16_t hl_and_de             = 0;
    std::uint16_t load_double_tile      = 0;
    std::uint16_t process_physics       = 0;
    std::uint16_t timer_stop            = 0;
    std::uint16_t clear_music           = 0;
    std::uint16_t main_state            = 0;
    std::uint16_t main_flags            = 0;
    std::uint16_t damaged_timer         = 0;
    std::uint16_t special_flags         = 0;
    std::uint16_t player_animation      = 0;
    std::uint16_t tile_copy_count       = 0;
    std::uint16_t status_effect         = 0;
    std::uint16_t dup_total_dp          = 0;
    std::uint16_t total_dp              = 0;
    std::uint16_t saved_dp              = 0;
    std::uint16_t moogle_timer          = 0;
    std::uint16_t bank_stack            = 0;
    std::uint16_t bank_stack_pointer    = 0;
};

struct RouteCase {
    std::string_view id;
    std::uint8_t held;
    std::uint8_t pressed;
    std::uint8_t special_flags;
};

constexpr std::array kRouteCases{
    RouteCase{"normal_attack", 0x10, 0x10, 0},
    RouteCase{"moogle_attack", 0x10, 0x10, kMoogle},
    RouteCase{"moogle_right", 0x01, 0, kMoogle},
    RouteCase{"stone_right", 0x01, 0, kStone},
};
constexpr std::size_t kPoseCaseCount = 3 * 4 * 2;
constexpr std::size_t kCaseCount     = 1 + kRouteCases.size() + kPoseCaseCount;

struct RouteTrace {
    int update_npc_calls         = 0;
    int sliding_calls            = 0;
    int step_calls               = 0;
    int attack_object_calls      = 0;
    int equipped_calls           = 0;
    int collision_calls          = 0;
    int sprite_calls             = 0;
    int walk_branch_hits         = 0;
    std::uint8_t sprite_argument = 0;
};

bool parse_args(int argc, char** argv, Options& options) {
    for (int index = 1; index < argc; ++index) {
        const std::string argument = argv[index];
        auto value                 = [&](std::string_view name) -> const char* {
            if (++index < argc) return argv[index];
            lucent::error("oracle", "{} requires a value", name);
            return nullptr;
        };
        if (argument == "--project-dir") {
            const char* path = value(argument);
            if (!path) return false;
            options.project_dir = path;
        } else if (argument == "--rom") {
            const char* path = value(argument);
            if (!path) return false;
            options.rom = path;
        } else if (argument == "--out") {
            const char* path = value(argument);
            if (!path) return false;
            options.output = path;
        } else if (argument == "--selftest") {
            options.selftest = true;
        } else {
            lucent::error("oracle", "unknown argument {}", argument);
            return false;
        }
    }
    return true;
}

bool require_symbol(const ffa::gb::SymbolTable& symbols, std::string_view name, std::uint8_t bank,
                    std::uint16_t& address, std::string& error) {
    const auto* symbol = symbols.find(name);
    if (!symbol || symbol->bank != bank) {
        error = std::format("player status consequence oracle requires {} in bank ${:02x}", name, bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& a, std::string& error) {
    return require_symbol(symbols, "setupMoogStatusEffect", 2, a.setup_moogle, error) &&
           require_symbol(symbols, "moogleTempZeroDP", 2, a.zero_moogle_dp, error) &&
           require_symbol(symbols, "endMoogStatusEffect", 2, a.end_moogle, error) &&
           require_symbol(symbols, "getModifiedPlayerState", 1, a.modified_player_state, error) &&
           require_symbol(symbols, "playerSpritesLoadPlayerSpriteTiles", 1, a.load_player_sprite, error) &&
           require_symbol(symbols, "gameStateNormal", 1, a.game_state_normal, error) &&
           require_symbol(symbols, "gameStateNormal.walk", 1, a.walk_branch, error) &&
           require_symbol(symbols, "updateNPCsAndBoss", 0, a.update_npcs, error) &&
           require_symbol(symbols, "getObjectSliding", 0, a.get_sliding, error) &&
           require_symbol(symbols, "checkStepAnimation", 0, a.check_step, error) &&
           require_symbol(symbols, "runPlayerAttackObjectFunctions_trampoline", 0, a.run_attack_objects, error) &&
           require_symbol(symbols, "useEquippedWeaponOrItem_trampoline", 0, a.use_equipped, error) &&
           require_symbol(symbols, "checkPlayfieldBoundaryCollision_trampoline", 0, a.boundary_collision, error) &&
           require_symbol(symbols, "getPlayerDirection", 0, a.get_player_direction, error) &&
           require_symbol(symbols, "getPlayerNearestTilePostion", 0, a.get_nearest_tile, error) &&
           require_symbol(symbols, "getRoomMetaTileAttributes", 0, a.get_tile_attributes, error) &&
           require_symbol(symbols, "HLandDE", 0, a.hl_and_de, error) &&
           require_symbol(symbols, "playerSpritesLoadDoubleTile", 0, a.load_double_tile, error) &&
           require_symbol(symbols, "processPhysicsForObject", 0, a.process_physics, error) &&
           require_symbol(symbols, "timerStop", 0, a.timer_stop, error) &&
           require_symbol(symbols, "clearTemporaryMusic", 0, a.clear_music, error) &&
           require_symbol(symbols, "wMainGameState", 0, a.main_state, error) &&
           require_symbol(symbols, "wMainGameStateFlags", 0, a.main_flags, error) &&
           require_symbol(symbols, "wPlayerDamagedTimer", 0, a.damaged_timer, error) &&
           require_symbol(symbols, "wPlayerSpecialFlags", 0, a.special_flags, error) &&
           require_symbol(symbols, "wPlayerAnimation", 0, a.player_animation, error) &&
           require_symbol(symbols, "wTileCopyRequestCount", 0, a.tile_copy_count, error) &&
           require_symbol(symbols, "wStatusEffect", 0, a.status_effect, error) &&
           require_symbol(symbols, "wDupTotalDP", 0, a.dup_total_dp, error) &&
           require_symbol(symbols, "wTotalDP", 0, a.total_dp, error) &&
           require_symbol(symbols, "wMoogleSavedDp", 0, a.saved_dp, error) &&
           require_symbol(symbols, "wMoogStatusEffectTimerNumber", 0, a.moogle_timer, error) &&
           require_symbol(symbols, "wBankStack", 0, a.bank_stack, error) &&
           require_symbol(symbols, "hBankStackPointer", 0, a.bank_stack_pointer, error);
}

bool invoke(ffa::gb::Machine& machine, const Addresses& a, std::uint16_t routine, std::uint8_t bank,
            ffa::gb::Machine::Registers input, ffa::gb::Machine::Registers& returned, std::string& error) {
    machine.poke(a.bank_stack_pointer, static_cast<std::uint8_t>(a.bank_stack));
    machine.poke(a.bank_stack, bank);
    machine.poke(0x2100, bank);
    input.sp = 0xDFF0;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

void set_stub_result(ffa::gb::Machine& machine, std::uint8_t accumulator, bool zero) {
    auto registers = machine.registers();
    registers.af   = static_cast<std::uint16_t>(accumulator << 8 | (zero ? 0x80 : 0));
    machine.set_registers(registers);
}

bool observe_defense(ffa::gb::Machine& machine, const Addresses& a, std::ostream& output, std::string& error) {
    constexpr std::uint8_t kInitialBase = 73;
    constexpr std::uint8_t kUpdatedBase = 91;
    machine.poke(a.special_flags, 0x22);
    machine.poke(a.status_effect, kMoogle);
    machine.poke(a.dup_total_dp, kInitialBase);
    machine.poke(a.total_dp, kInitialBase);
    machine.poke(a.moogle_timer, 3);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
    int timer_stop_calls  = 0;
    int clear_music_calls = 0;
    machine.set_ret_stubs(std::array{a.timer_stop, a.clear_music});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == a.timer_stop) ++timer_stop_calls;
        if (pc == a.clear_music) ++clear_music_calls;
        return false;
    });
    ffa::gb::Machine::Registers returned;
    if (!invoke(machine, a, a.setup_moogle, 2, machine.registers(), returned, error)) return false;
    const auto first_saved  = machine.peek(a.saved_dp);
    const auto first_dup    = machine.peek(a.dup_total_dp);
    const auto first_total  = machine.peek(a.total_dp);
    const auto active_flags = machine.peek(a.special_flags);

    machine.poke(a.dup_total_dp, kUpdatedBase);
    machine.poke(a.total_dp, kUpdatedBase);
    if (!invoke(machine, a, a.zero_moogle_dp, 2, machine.registers(), returned, error)) return false;
    const auto updated_saved = machine.peek(a.saved_dp);
    const auto updated_dup   = machine.peek(a.dup_total_dp);
    const auto updated_total = machine.peek(a.total_dp);
    if (!invoke(machine, a, a.end_moogle, 2, machine.registers(), returned, error)) return false;

    output << std::format("{{\"record\":\"case\",\"case_id\":\"defense_transaction\",\"kind\":\"defense\","
                          "\"initial_base\":{},\"updated_base\":{},\"active_effective\":{},"
                          "\"updated_effective\":{},\"cleared_effective\":{},\"guest_first_saved\":{},"
                          "\"guest_first_dup\":{},\"guest_first_total\":{},\"guest_active_flags\":{},"
                          "\"guest_updated_saved\":{},\"guest_updated_dup\":{},\"guest_updated_total\":{},"
                          "\"guest_cleared_flags\":{},\"guest_cleared_status\":{},\"guest_timer_stop_calls\":{},"
                          "\"guest_clear_music_calls\":{}}}\n",
                          kInitialBase, kUpdatedBase, first_total, updated_total, machine.peek(a.total_dp), first_saved,
                          first_dup, first_total, active_flags, updated_saved, updated_dup, updated_total,
                          machine.peek(a.special_flags), machine.peek(a.status_effect), timer_stop_calls,
                          clear_music_calls);
    return true;
}

bool observe_route(ffa::gb::Machine& machine, const Addresses& a, const RouteCase& test_case, std::ostream& output,
                   std::string& error) {
    machine.poke(a.main_state, 0);
    machine.poke(a.main_flags, 0);
    machine.poke(a.damaged_timer, 0);
    machine.poke(a.special_flags, test_case.special_flags);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
    RouteTrace trace;
    machine.set_ret_stubs(std::array{a.update_npcs, a.get_sliding, a.check_step, a.run_attack_objects, a.use_equipped,
                                     a.boundary_collision, a.load_player_sprite});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        const auto bank = machine.rom_bank();
        if (pc == a.update_npcs) ++trace.update_npc_calls;
        if (pc == a.get_sliding) {
            ++trace.sliding_calls;
            set_stub_result(machine, 0, true);
        }
        if (pc == a.check_step) {
            ++trace.step_calls;
            set_stub_result(machine, 0, true);
        }
        if (pc == a.run_attack_objects) {
            ++trace.attack_object_calls;
            set_stub_result(machine, 0, true);
        }
        if (pc == a.use_equipped) {
            ++trace.equipped_calls;
            set_stub_result(machine, 0, true);
        }
        if (pc == a.boundary_collision) {
            ++trace.collision_calls;
            set_stub_result(machine, 0, false);
        }
        if (bank == 1 && pc == a.walk_branch) ++trace.walk_branch_hits;
        if (bank == 1 && pc == a.load_player_sprite) {
            ++trace.sprite_calls;
            trace.sprite_argument = machine.registers().a();
        }
        return false;
    });
    auto input = machine.registers();
    input.de   = static_cast<std::uint16_t>(test_case.held << 8 | test_case.pressed);
    ffa::gb::Machine::Registers returned;
    if (!invoke(machine, a, a.game_state_normal, 1, input, returned, error)) return false;

    const bool action_dispatched = trace.equipped_calls == 1;
    const bool movement_routed   = trace.walk_branch_hits == 1;
    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"kind\":\"route\","
                          "\"held\":{},\"pressed\":{},\"special_flags\":{},\"action_dispatched\":{},"
                          "\"movement_routed\":{},\"direction\":{},\"final_main_state\":{},"
                          "\"guest_update_npc_calls\":{},\"guest_sliding_calls\":{},\"guest_step_calls\":{},"
                          "\"guest_attack_object_calls\":{},\"guest_equipped_calls\":{},"
                          "\"guest_collision_calls\":{},\"guest_sprite_calls\":{}}}\n",
                          test_case.id, test_case.held, test_case.pressed, test_case.special_flags,
                          action_dispatched ? "true" : "false", movement_routed ? "true" : "false",
                          movement_routed ? trace.sprite_argument & 0x0F : 0, machine.peek(a.main_state),
                          trace.update_npc_calls, trace.sliding_calls, trace.step_calls, trace.attack_object_calls,
                          trace.equipped_calls, trace.collision_calls, trace.sprite_calls);
    return true;
}

std::uint8_t direction_mask(int direction) { return static_cast<std::uint8_t>(1U << direction); }

bool observe_pose(ffa::gb::Machine& machine, const Addresses& a, std::string_view form, int direction, bool walking,
                  std::ostream& output, std::string& error) {
    const std::uint8_t special_flags = form == "moogle" ? kMoogle : form == "stone" ? kStone : 0;
    const auto mask                  = direction_mask(direction);
    machine.poke(a.special_flags, special_flags);
    machine.poke(a.main_flags, 0);
    machine.poke(a.player_animation, 0xFF);
    machine.poke(a.tile_copy_count, 0);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
    int double_tile_calls = 0;
    int physics_calls     = 0;
    machine.set_ret_stubs(std::array{a.get_player_direction, a.get_nearest_tile, a.get_tile_attributes, a.hl_and_de,
                                     a.load_double_tile, a.process_physics});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == a.get_player_direction) set_stub_result(machine, mask, false);
        if (pc == a.hl_and_de) set_stub_result(machine, 0, true);
        if (pc == a.load_double_tile) ++double_tile_calls;
        if (pc == a.process_physics) ++physics_calls;
        return false;
    });
    auto input           = machine.registers();
    const auto selection = walking ? static_cast<std::uint8_t>(0x90 | mask) : 0;
    input.af             = static_cast<std::uint16_t>(selection) << 8;
    input.bc             = static_cast<std::uint16_t>((walking ? 0x10 : 0) << 8);
    ffa::gb::Machine::Registers returned;
    if (!invoke(machine, a, a.load_player_sprite, 1, input, returned, error)) return false;
    const auto animation = machine.peek(a.player_animation);
    const auto case_id   = std::format("{}_{}_{}", form, direction, walking ? "walk" : "stand");
    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"kind\":\"pose\","
                          "\"form\":\"{}\",\"direction\":{},\"requested_walking\":{},\"animation\":{},"
                          "\"guest_double_tile_calls\":{},\"guest_physics_calls\":{}}}\n",
                          case_id, form, direction, walking ? "true" : "false", animation, double_tile_calls,
                          physics_calls);
    return true;
}

bool selftest() {
    if (kRouteCases.size() != 4 || kPoseCaseCount != 24 || kCaseCount != 29) return false;
    lucent::info("oracle", "player status consequence oracle selftest: 1 defense, 4 route, and 24 pose cases declared");
    return true;
}

} // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");
    Options options;
    if (!parse_args(argc, argv, options)) return 2;
    if (options.selftest) return selftest() ? 0 : 1;
    if (options.output.empty()) {
        lucent::error("oracle", "--out is required");
        return 2;
    }

    ffa::load_dotenv(options.project_dir / ".env");
    const auto loaded = ffa::load_roms(options.project_dir, options.rom);
    if (!loaded.ok) {
        lucent::error("oracle", "{}", loaded.error);
        return 1;
    }
    ffa::gb::SymbolTable symbols;
    std::string error;
    if (!symbols.load(options.project_dir / "third_party/FFA-Disassembly/rom.sym", error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    Addresses addresses;
    if (!bind_addresses(symbols, addresses, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }

    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (output)
        output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                              "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                              "\"declared_cases\":{}}}\n",
                              kSchema, loaded.roms->base.sha1, kCaseCount);
    bool observed = static_cast<bool>(output);
    if (observed) {
        ffa::gb::Machine machine;
        observed = machine.load(loaded.roms->base.data, error) && observe_defense(machine, addresses, output, error);
    }
    for (const auto& test_case : kRouteCases) {
        ffa::gb::Machine machine;
        observed = observed && machine.load(loaded.roms->base.data, error) &&
                   observe_route(machine, addresses, test_case, output, error);
    }
    constexpr std::array forms{"normal", "moogle", "stone"};
    for (const auto form : forms) {
        for (int direction = 0; direction < 4; ++direction) {
            for (const bool walking : {false, true}) {
                ffa::gb::Machine machine;
                observed = observed && machine.load(loaded.roms->base.data, error) &&
                           observe_pose(machine, addresses, form, direction, walking, output, error);
            }
        }
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write player status observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest player status consequence oracle wrote {}/{} cases to {}", kCaseCount, kCaseCount,
                 options.output.string());
    return 0;
}
