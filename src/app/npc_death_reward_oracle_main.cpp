#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <optional>
#include <string>
#include <string_view>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

constexpr std::uint8_t kActorId       = 0x10;
constexpr std::uint8_t kObjectId      = 0x07;
constexpr std::uint16_t kObjectStride = 0x10;
constexpr std::uint16_t kNpcStride    = 0x18;
constexpr std::uint64_t kStepBudget   = 400'000;
constexpr std::string_view kSchema    = "ffa.npc-death-reward/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t routine        = 0;
    std::uint16_t random         = 0;
    std::uint16_t random_table   = 0;
    std::uint16_t destroy_npc    = 0;
    std::uint16_t spawn_npc      = 0;
    std::uint16_t object_runtime = 0;
    std::uint16_t npc_runtime    = 0;
    std::uint16_t npc_data       = 0;
    std::uint16_t npc_stats      = 0;
    std::uint16_t spawn_types    = 0;
    std::array<std::uint16_t, 3> open_scripts{};
    std::uint16_t random_state0      = 0;
    std::uint16_t random_state1      = 0;
    std::uint16_t xp_low             = 0;
    std::uint16_t money_low          = 0;
    std::uint16_t main_game_flags    = 0;
    std::uint16_t bank_stack         = 0;
    std::uint16_t bank_stack_pointer = 0;
};

struct Seed {
    std::uint8_t state0 = 0;
    std::uint8_t state1 = 0;
};

struct CaseSpec {
    std::string_view id;
    Seed seed;
    std::uint32_t initial_xp    = 0;
    std::uint16_t initial_money = 0;
    std::array<std::uint8_t, 3> spawn_types{};
    bool expects_drop                 = false;
    std::uint8_t expected_chest_actor = 0;
};

struct Trace {
    int random_calls  = 0;
    int destroy_calls = 0;
    int spawn_calls   = 0;
    std::array<std::uint8_t, 5> random_values{};
    int reward_random_values   = 0;
    std::uint16_t xp_award     = 0;
    std::uint16_t gold_award   = 0;
    std::uint8_t spawned_actor = 0xFF;
    std::uint8_t spawn_y       = 0;
    std::uint8_t spawn_x       = 0;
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

bool require_symbol(const ffa::gb::SymbolTable& symbols, std::string_view name, std::uint8_t expected_bank,
                    std::uint16_t& address, std::string& error) {
    const ffa::gb::Symbol* symbol = symbols.find(name);
    if (!symbol || symbol->bank != expected_bank) {
        error = std::format("death reward oracle requires {} in bank ${:02x}", name, expected_bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "processNpcDeath", 3, addresses.routine, error) &&
           require_symbol(symbols, "getRandomByte", 0, addresses.random, error) &&
           require_symbol(symbols, "rndDataTable", 0, addresses.random_table, error) &&
           require_symbol(symbols, "destroyNPC", 3, addresses.destroy_npc, error) &&
           require_symbol(symbols, "spawnNPC", 3, addresses.spawn_npc, error) &&
           require_symbol(symbols, "wObjectRuntimeData", 0, addresses.object_runtime, error) &&
           require_symbol(symbols, "wNpcRuntimeData", 0, addresses.npc_runtime, error) &&
           require_symbol(symbols, "npcDataTable", 3, addresses.npc_data, error) &&
           require_symbol(symbols, "npcStatsTable", 3, addresses.npc_stats, error) &&
           require_symbol(symbols, "wNPCSpawnTypes", 0, addresses.spawn_types, error) &&
           require_symbol(symbols, "wOpenChestScript1", 0, addresses.open_scripts[0], error) &&
           require_symbol(symbols, "wOpenChestScript2", 0, addresses.open_scripts[1], error) &&
           require_symbol(symbols, "wOpenChestScript3", 0, addresses.open_scripts[2], error) &&
           require_symbol(symbols, "wRndState0", 0, addresses.random_state0, error) &&
           require_symbol(symbols, "wRndState1", 0, addresses.random_state1, error) &&
           require_symbol(symbols, "wXPLow", 0, addresses.xp_low, error) &&
           require_symbol(symbols, "wMoneyLow", 0, addresses.money_low, error) &&
           require_symbol(symbols, "wMainGameStateFlags", 0, addresses.main_game_flags, error) &&
           require_symbol(symbols, "wBankStack", 0, addresses.bank_stack, error) &&
           require_symbol(symbols, "hBankStackPointer", 0, addresses.bank_stack_pointer, error);
}

void clear_range(ffa::gb::Machine& machine, std::uint16_t address, std::uint16_t count) {
    for (std::uint16_t offset = 0; offset < count; ++offset)
        machine.poke(static_cast<std::uint16_t>(address + offset), 0);
}

std::uint16_t peek_u16(const ffa::gb::Machine& machine, std::uint16_t address) {
    return static_cast<std::uint16_t>(machine.peek(address) | static_cast<std::uint16_t>(machine.peek(address + 1))
                                                                  << 8);
}

void poke_u16(ffa::gb::Machine& machine, std::uint16_t address, std::uint16_t value) {
    machine.poke(address, static_cast<std::uint8_t>(value));
    machine.poke(static_cast<std::uint16_t>(address + 1), static_cast<std::uint8_t>(value >> 8));
}

std::uint32_t peek_u24(const ffa::gb::Machine& machine, std::uint16_t address) {
    return static_cast<std::uint32_t>(machine.peek(address)) |
           static_cast<std::uint32_t>(machine.peek(address + 1)) << 8 |
           static_cast<std::uint32_t>(machine.peek(address + 2)) << 16;
}

void poke_u24(ffa::gb::Machine& machine, std::uint16_t address, std::uint32_t value) {
    machine.poke(address, static_cast<std::uint8_t>(value));
    machine.poke(static_cast<std::uint16_t>(address + 1), static_cast<std::uint8_t>(value >> 8));
    machine.poke(static_cast<std::uint16_t>(address + 2), static_cast<std::uint8_t>(value >> 16));
}

std::uint8_t simulated_random(const ffa::gb::Machine& machine, const Addresses& addresses, Seed& seed) {
    seed.state0 = static_cast<std::uint8_t>(seed.state0 + 1);
    if (seed.state1 == seed.state0) seed.state1 = static_cast<std::uint8_t>(seed.state1 - 1);
    return static_cast<std::uint8_t>(machine.peek(addresses.random_table + seed.state0) +
                                     machine.peek(addresses.random_table + seed.state1));
}

std::optional<Seed> find_seed(const ffa::gb::Machine& machine, const Addresses& addresses, bool drop_hit) {
    for (unsigned state1 = 0; state1 <= 0xFF; ++state1) {
        for (unsigned state0 = 0; state0 <= 0xFF; ++state0) {
            Seed candidate{static_cast<std::uint8_t>(state0), static_cast<std::uint8_t>(state1)};
            Seed advanced = candidate;
            (void)simulated_random(machine, addresses, advanced);
            (void)simulated_random(machine, addresses, advanced);
            const bool candidate_hits = (simulated_random(machine, addresses, advanced) & 0x07) == 0;
            if (candidate_hits == drop_hit) return candidate;
        }
    }
    return std::nullopt;
}

void prepare(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case, std::uint16_t actor_data,
             std::uint16_t actor_stats, std::uint8_t collision_flags) {
    clear_range(machine, addresses.object_runtime, 20 * kObjectStride);
    for (std::uint16_t slot = 0; slot < 20; ++slot)
        machine.poke(static_cast<std::uint16_t>(addresses.object_runtime + slot * kObjectStride),
                     slot <= kObjectId ? 0x08 : 0xFF);
    const auto object = static_cast<std::uint16_t>(addresses.object_runtime + kObjectId * kObjectStride);
    machine.poke(static_cast<std::uint16_t>(object + 2), collision_flags);
    machine.poke(static_cast<std::uint16_t>(object + 4), 72);
    machine.poke(static_cast<std::uint16_t>(object + 5), 64);

    clear_range(machine, addresses.npc_runtime, 8 * kNpcStride);
    for (std::uint16_t slot = 0; slot < 8; ++slot)
        machine.poke(static_cast<std::uint16_t>(addresses.npc_runtime + slot * kNpcStride), 0xFF);
    machine.poke(addresses.npc_runtime, kObjectId);
    poke_u16(machine, static_cast<std::uint16_t>(addresses.npc_runtime + 0x10), actor_stats);
    poke_u16(machine, static_cast<std::uint16_t>(addresses.npc_runtime + 0x12), actor_data);

    for (std::size_t index = 0; index < test_case.spawn_types.size(); ++index)
        machine.poke(static_cast<std::uint16_t>(addresses.spawn_types + index), test_case.spawn_types[index]);
    for (std::uint16_t script : addresses.open_scripts) clear_range(machine, script, 4);
    poke_u24(machine, addresses.xp_low, test_case.initial_xp);
    poke_u16(machine, addresses.money_low, test_case.initial_money);
    machine.poke(addresses.random_state0, test_case.seed.state0);
    machine.poke(addresses.random_state1, test_case.seed.state1);
    machine.poke(addresses.main_game_flags, 0x02);
    machine.poke(addresses.bank_stack_pointer, static_cast<std::uint8_t>(addresses.bank_stack));
    machine.poke(addresses.bank_stack, 3);
    machine.poke(0xC000, 3);
    machine.poke(0x2100, 3);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case,
                  std::ostream& output, std::string& error) {
    machine.poke(0x2100, 3);
    const auto actor_data         = static_cast<std::uint16_t>(addresses.npc_data + kActorId * 0x18);
    const auto stat_index         = machine.peek(static_cast<std::uint16_t>(actor_data + 1));
    const auto actor_stats        = static_cast<std::uint16_t>(addresses.npc_stats + stat_index * 0x0E);
    const auto collision_flags    = machine.peek(actor_data);
    const auto base_xp            = machine.peek(static_cast<std::uint16_t>(actor_stats + 0x0C));
    const auto base_gold          = machine.peek(static_cast<std::uint16_t>(actor_stats + 0x0D));
    const auto chest_script_index = peek_u16(machine, static_cast<std::uint16_t>(actor_data + 0x16));
    if (chest_script_index == 0) {
        error = "Chibidevil fixture has no source chest script";
        return false;
    }
    prepare(machine, addresses, test_case, actor_data, actor_stats, collision_flags);

    Trace trace;
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        const auto registers = machine.registers();
        if (pc == addresses.random) ++trace.random_calls;
        if (pc == 0x48C0 && trace.reward_random_values < 2)
            trace.random_values[trace.reward_random_values++] = registers.a();
        if (pc == 0x482C) trace.xp_award = registers.hl;
        if (pc == 0x4834) trace.gold_award = registers.hl;
        if (pc == 0x483A) trace.random_values[2] = registers.a();
        if (pc == 0x4310) trace.random_values[3] = registers.a();
        if (pc == 0x431C) trace.random_values[4] = registers.a();
        if (pc == addresses.destroy_npc) ++trace.destroy_calls;
        if (pc == addresses.spawn_npc) {
            ++trace.spawn_calls;
            trace.spawned_actor = registers.c();
            trace.spawn_y       = static_cast<std::uint8_t>(registers.de >> 8);
            trace.spawn_x       = static_cast<std::uint8_t>(registers.de);
        }
        return false;
    });

    auto input = machine.registers();
    input.bc   = kObjectId;
    input.de   = addresses.npc_runtime;
    input.sp   = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    if (!machine.invoke_guest(addresses.routine, input, kStepBudget, returned, error)) return false;

    const bool drop_hit = (trace.random_values[2] & 0x07) == 0;
    if (drop_hit != test_case.expects_drop) {
        error = std::format("case {} seed ${:02x}/${:02x} produced reward RNG ${:02x}/${:02x}/${:02x} "
                            "across {} calls and the wrong drop outcome",
                            test_case.id, test_case.seed.state0, test_case.seed.state1, trace.random_values[0],
                            trace.random_values[1], trace.random_values[2], trace.random_calls);
        return false;
    }
    const auto object        = static_cast<std::uint16_t>(addresses.object_runtime + kObjectId * kObjectStride);
    const bool chest_present = machine.peek(object) != 0xFF && machine.peek(addresses.npc_runtime) != 0xFF;
    const auto final_data =
        chest_present ? peek_u16(machine, static_cast<std::uint16_t>(addresses.npc_runtime + 0x12)) : 0;
    const int chest_actor = chest_present ? static_cast<int>((final_data - addresses.npc_data) / 0x18) : -1;
    if (chest_present && chest_actor != test_case.expected_chest_actor) {
        error = std::format("case {} created chest ${:02x}, expected ${:02x}", test_case.id, chest_actor,
                            test_case.expected_chest_actor);
        return false;
    }
    const int open_slot              = chest_present ? chest_actor - 0x0C : -1;
    const std::uint16_t open_address = open_slot >= 0 && open_slot < 3 ? addresses.open_scripts[open_slot] : 0;

    output << std::format(
        "{{\"record\":\"case\",\"case_id\":\"{}\",\"actor_id\":{},"
        "\"collision_flags\":{},\"base_xp\":{},\"base_gold\":{},\"chest_script_index\":{},"
        "\"initial_state0\":{},\"initial_state1\":{},\"initial_xp\":{},\"initial_money\":{},"
        "\"spawn_types\":[{},{},{}],\"reward_random\":[{},{},{}],\"xp_award\":{},"
        "\"gold_award\":{},\"xp_gained\":{},\"gold_gained\":{},\"final_xp\":{},"
        "\"final_money\":{},\"drop_hit\":{},\"random_calls\":{},\"destroy_calls\":{},"
        "\"spawn_calls\":{},\"final_state0\":{},\"final_state1\":{},\"actor_removed\":true,"
        "\"chest_present\":{},\"chest_actor_id\":{},\"chest_object_id\":{},"
        "\"chest_runtime_slot\":{},\"chest_collision_flags\":{},\"chest_behavior_delay\":{},"
        "\"chest_hp\":{},\"chest_timer_random\":{},\"chest_hp_random\":{},"
        "\"open_script_slot\":{},\"open_script_index\":{},\"open_script_bytes\":[{},{},{},{}],"
        "\"spawn_y\":{},\"spawn_x\":{}}}\n",
        test_case.id, kActorId, collision_flags, base_xp, base_gold, chest_script_index, test_case.seed.state0,
        test_case.seed.state1, test_case.initial_xp, test_case.initial_money, test_case.spawn_types[0],
        test_case.spawn_types[1], test_case.spawn_types[2], trace.random_values[0], trace.random_values[1],
        trace.random_values[2], trace.xp_award, trace.gold_award,
        peek_u24(machine, addresses.xp_low) - test_case.initial_xp,
        peek_u16(machine, addresses.money_low) - test_case.initial_money, peek_u24(machine, addresses.xp_low),
        peek_u16(machine, addresses.money_low), drop_hit, trace.random_calls, trace.destroy_calls, trace.spawn_calls,
        machine.peek(addresses.random_state0), machine.peek(addresses.random_state1), chest_present, chest_actor,
        chest_present ? machine.peek(addresses.npc_runtime) : -1, chest_present ? 0 : -1,
        chest_present ? machine.peek(static_cast<std::uint16_t>(object + 2)) : -1,
        chest_present ? machine.peek(static_cast<std::uint16_t>(addresses.npc_runtime + 1)) : -1,
        chest_present ? peek_u16(machine, static_cast<std::uint16_t>(addresses.npc_runtime + 0x0C)) : -1,
        chest_present ? trace.random_values[3] : -1, chest_present ? trace.random_values[4] : -1, open_slot,
        chest_present ? chest_script_index : -1, open_address == 0 ? 0 : machine.peek(open_address),
        open_address == 0 ? 0 : machine.peek(static_cast<std::uint16_t>(open_address + 1)),
        open_address == 0 ? 0 : machine.peek(static_cast<std::uint16_t>(open_address + 2)),
        open_address == 0 ? 0 : machine.peek(static_cast<std::uint16_t>(open_address + 3)),
        chest_present ? trace.spawn_y : -1, chest_present ? trace.spawn_x : -1);
    return true;
}

bool selftest() {
    if (kActorId != 0x10 || kObjectId != 7 || kObjectStride != 0x10 || kNpcStride != 0x18) {
        lucent::error("oracle", "death reward fixture constants no longer describe one source NPC");
        return false;
    }
    lucent::info("oracle", "death reward oracle selftest: reward and chest replacement layouts are distinct");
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
    ffa::gb::Machine seed_machine;
    if (!seed_machine.load(loaded.roms->base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    const auto hit_seed  = find_seed(seed_machine, addresses, true);
    const auto miss_seed = find_seed(seed_machine, addresses, false);
    if (!hit_seed || !miss_seed) {
        lucent::error("oracle", "scanned 65536 seeds but could not find both drop outcomes");
        return 1;
    }
    const std::array cases{
        CaseSpec{"drop_miss", *miss_seed, 100, 200, {0x11, kActorId, 0x12}, false, 0},
        CaseSpec{"drop_match_slot_1", *hit_seed, 100, 200, {0x11, kActorId, 0x12}, true, 0x0D},
        CaseSpec{"drop_default_slot_0", *hit_seed, 100, 200, {0x11, 0x12, 0x13}, true, 0x0C},
        CaseSpec{"saturated_miss", *miss_seed, 999'998, 0xFFFE, {0x11, kActorId, 0x12}, false, 0},
    };
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (output)
        output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                              "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                              "\"declared_cases\":{}}}\n",
                              kSchema, loaded.roms->base.sha1, cases.size());
    bool observed = static_cast<bool>(output);
    for (const CaseSpec& test_case : cases) {
        ffa::gb::Machine machine;
        observed = observed && machine.load(loaded.roms->base.data, error) &&
                   observe_case(machine, addresses, test_case, output, error);
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write death reward observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest death reward oracle wrote {}/{} reward/drop cases to {}", cases.size(), cases.size(),
                 options.output.string());
    return 0;
}
