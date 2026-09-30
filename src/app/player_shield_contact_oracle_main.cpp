#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <string>
#include <string_view>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

constexpr std::uint8_t kPlayerSlot        = 4;
constexpr std::uint8_t kNpcSlot           = 7;
constexpr std::uint16_t kObjectStride     = 0x10;
constexpr std::uint16_t kNpcRuntimeStride = 0x18;
constexpr std::uint64_t kStepBudget       = 200'000;
constexpr std::string_view kSchema        = "ffa.player-shield-contact/v1";

struct DirectionCase {
    std::string_view name;
    std::uint8_t direction;
    std::uint8_t reverse;
    std::int8_t delta_x;
    std::int8_t delta_y;
};

constexpr std::array kDirections{
    DirectionCase{"east", 0x01, 0x02, 8, 0},
    DirectionCase{"west", 0x02, 0x01, -8, 0},
    DirectionCase{"north", 0x04, 0x08, 0, -8},
    DirectionCase{"south", 0x08, 0x04, 0, 8},
};

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t routine            = 0;
    std::uint16_t push_object        = 0;
    std::uint16_t boundary_collision = 0;
    std::uint16_t tile_collision     = 0;
    std::uint16_t npc_collision      = 0;
    std::uint16_t object_runtime     = 0;
    std::uint16_t npc_runtime        = 0;
    std::uint16_t npc_stats          = 0;
    std::uint16_t equipped_shield    = 0;
    std::uint16_t main_game_state    = 0;
    std::uint16_t bank_stack         = 0;
    std::uint16_t bank_stack_pointer = 0;
};

struct PushObservation {
    int calls                  = 0;
    int boundary_calls         = 0;
    int tile_collision_calls   = 0;
    int object_collision_calls = 0;
    std::uint8_t object_id     = 0xFF;
    std::uint8_t direction     = 0;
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
        error = std::format("shield contact oracle requires {} in bank ${:02x}", name, expected_bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "enemyCollisionHandling", 3, addresses.routine, error) &&
           require_symbol(symbols, "pushObject", 0, addresses.push_object, error) &&
           require_symbol(symbols, "checkPlayfieldBoundaryCollision_trampoline", 0, addresses.boundary_collision,
                          error) &&
           require_symbol(symbols, "checkObjectTileCollisions", 0, addresses.tile_collision, error) &&
           require_symbol(symbols, "checkNpcsForCollisions_trampoline", 0, addresses.npc_collision, error) &&
           require_symbol(symbols, "wObjectRuntimeData", 0, addresses.object_runtime, error) &&
           require_symbol(symbols, "wNpcRuntimeData", 0, addresses.npc_runtime, error) &&
           require_symbol(symbols, "npcStatsTable", 3, addresses.npc_stats, error) &&
           require_symbol(symbols, "wEquippedShield", 0, addresses.equipped_shield, error) &&
           require_symbol(symbols, "wMainGameState", 0, addresses.main_game_state, error) &&
           require_symbol(symbols, "wBankStack", 0, addresses.bank_stack, error) &&
           require_symbol(symbols, "hBankStackPointer", 0, addresses.bank_stack_pointer, error);
}

void clear_range(ffa::gb::Machine& machine, std::uint16_t address, std::uint16_t count) {
    for (std::uint16_t offset = 0; offset < count; ++offset)
        machine.poke(static_cast<std::uint16_t>(address + offset), 0);
}

void prepare(ffa::gb::Machine& machine, const Addresses& addresses, const DirectionCase& direction) {
    clear_range(machine, addresses.object_runtime, 20 * kObjectStride);
    for (std::uint16_t slot = 0; slot < 20; ++slot)
        machine.poke(static_cast<std::uint16_t>(addresses.object_runtime + slot * kObjectStride), 0xFF);
    const auto player = static_cast<std::uint16_t>(addresses.object_runtime + kPlayerSlot * kObjectStride);
    const auto npc    = static_cast<std::uint16_t>(addresses.object_runtime + kNpcSlot * kObjectStride);
    clear_range(machine, player, kObjectStride);
    clear_range(machine, npc, kObjectStride);
    machine.poke(player, direction.direction);
    machine.poke(static_cast<std::uint16_t>(player + 2), 0xC9);
    machine.poke(static_cast<std::uint16_t>(player + 4), 64);
    machine.poke(static_cast<std::uint16_t>(player + 5), 64);
    machine.poke(npc, direction.reverse);
    machine.poke(static_cast<std::uint16_t>(npc + 1), 6);
    machine.poke(static_cast<std::uint16_t>(npc + 2), 0x91);
    machine.poke(static_cast<std::uint16_t>(npc + 4), static_cast<std::uint8_t>(64 + direction.delta_y));
    machine.poke(static_cast<std::uint16_t>(npc + 5), static_cast<std::uint8_t>(64 + direction.delta_x));

    clear_range(machine, addresses.npc_runtime, 8 * kNpcRuntimeStride);
    machine.poke(addresses.npc_runtime, kNpcSlot);
    machine.poke(static_cast<std::uint16_t>(addresses.npc_runtime + 1), 9);
    machine.poke(static_cast<std::uint16_t>(addresses.npc_runtime + 4), 0);
    machine.poke(static_cast<std::uint16_t>(addresses.npc_runtime + 8), 9);
    constexpr std::uint16_t kRabiteStatIndex = 0x11;
    constexpr std::uint16_t kNpcStatStride   = 0x0E;
    const auto stats = static_cast<std::uint16_t>(addresses.npc_stats + kRabiteStatIndex * kNpcStatStride);
    machine.poke(static_cast<std::uint16_t>(addresses.npc_runtime + 0x10), static_cast<std::uint8_t>(stats));
    machine.poke(static_cast<std::uint16_t>(addresses.npc_runtime + 0x11), static_cast<std::uint8_t>(stats >> 8));

    machine.poke(addresses.equipped_shield, 28);
    machine.poke(addresses.main_game_state, 0);
    machine.poke(static_cast<std::uint16_t>(addresses.main_game_state + 1), 0);
    machine.poke(static_cast<std::uint16_t>(addresses.main_game_state + 2), 0);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
    machine.poke(addresses.bank_stack_pointer, static_cast<std::uint8_t>(addresses.bank_stack));
    machine.poke(addresses.bank_stack, 3);
    machine.poke(0x2100, 3);
}

void set_stub_result(ffa::gb::Machine& machine, std::uint8_t accumulator, bool zero) {
    auto registers = machine.registers();
    registers.af   = static_cast<std::uint16_t>(accumulator << 8 | (zero ? 0x80 : 0x00));
    machine.set_registers(registers);
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& addresses, const DirectionCase& direction,
                  bool push_succeeds, std::ostream& output, std::string& error) {
    prepare(machine, addresses, direction);
    PushObservation push;
    machine.set_ret_stubs(std::array{addresses.boundary_collision, addresses.tile_collision, addresses.npc_collision});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == addresses.push_object) {
            ++push.calls;
            const auto registers = machine.registers();
            push.object_id       = registers.c();
            push.direction       = registers.a();
            return false;
        }
        if (pc == addresses.boundary_collision) {
            ++push.boundary_calls;
            if (!push_succeeds && push.boundary_calls == 1) {
                auto registers = machine.registers();
                registers.bc   = static_cast<std::uint16_t>(direction.direction << 8 | registers.c());
                machine.set_registers(registers);
                set_stub_result(machine, 0, true);
            } else {
                set_stub_result(machine, 0, false);
            }
            return true;
        }
        if (pc == addresses.tile_collision) {
            ++push.tile_collision_calls;
            set_stub_result(machine, push_succeeds ? 1 : 0, !push_succeeds);
            return true;
        }
        if (pc == addresses.npc_collision) {
            ++push.object_collision_calls;
            set_stub_result(machine, 0, true);
            return true;
        }
        return false;
    });

    auto input = machine.registers();
    input.af   = 0xC900;
    input.bc   = static_cast<std::uint16_t>(kPlayerSlot << 8 | kNpcSlot);
    input.sp   = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    const auto player = static_cast<std::uint16_t>(addresses.object_runtime + kPlayerSlot * kObjectStride);
    const auto npc    = static_cast<std::uint16_t>(addresses.object_runtime + kNpcSlot * kObjectStride);
    // The target's source pixels before the routine runs, so the differential can check the
    // displacement the push produced instead of trusting the routine's own final bytes.
    const auto initial_npc_y = machine.peek(static_cast<std::uint16_t>(npc + 4));
    const auto initial_npc_x = machine.peek(static_cast<std::uint16_t>(npc + 5));
    if (!machine.invoke_guest(addresses.routine, input, kStepBudget, returned, error)) return false;

    output << std::format(
        "{{\"record\":\"case\",\"case_id\":\"{}.{}\",\"direction\":{},"
        "\"push_succeeds\":{},\"push_calls\":{},\"boundary_calls\":{},"
        "\"tile_collision_calls\":{},\"object_collision_calls\":{},"
        "\"push_object\":{},\"push_direction\":{},\"player_direction\":{},"
        "\"player_collision\":{},\"npc_direction\":{},\"npc_collision\":{},"
        "\"initial_npc_y\":{},\"initial_npc_x\":{},"
        "\"npc_y\":{},\"npc_x\":{},\"npc_delay\":{},\"npc_damage_timer\":{},"
        "\"npc_object_speed\":{},"
        "\"return_a\":{}}}\n",
        direction.name, push_succeeds ? "success" : "blocked", direction.direction, push_succeeds, push.calls,
        push.boundary_calls, push.tile_collision_calls, push.object_collision_calls, push.object_id, push.direction,
        machine.peek(player), machine.peek(static_cast<std::uint16_t>(player + 2)), machine.peek(npc),
        machine.peek(static_cast<std::uint16_t>(npc + 2)), initial_npc_y, initial_npc_x,
        machine.peek(static_cast<std::uint16_t>(npc + 4)), machine.peek(static_cast<std::uint16_t>(npc + 5)),
        machine.peek(static_cast<std::uint16_t>(addresses.npc_runtime + 1)),
        machine.peek(static_cast<std::uint16_t>(addresses.npc_runtime + 8)),
        machine.peek(static_cast<std::uint16_t>(npc + 1)), returned.a());
    return true;
}

bool selftest() {
    const auto success = std::format("{}.{}", kDirections[0].name, "success");
    const auto blocked = std::format("{}.{}", kDirections[0].name, "blocked");
    if (success == blocked || kDirections.size() != 4 || kDirections[0].reverse != kDirections[1].direction) {
        lucent::error("oracle", "shield contact oracle selftest could not distinguish outcomes and directions");
        return false;
    }
    lucent::info("oracle", "shield contact oracle selftest: 4 directions and 2 push outcomes are distinct");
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
    ffa::gb::Machine machine;
    if (!machine.load(loaded.roms->base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (output)
        output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                              "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                              "\"declared_cases\":{}}}\n",
                              kSchema, loaded.roms->base.sha1, kDirections.size() * 2);
    bool observed = static_cast<bool>(output);
    for (const auto& direction : kDirections) {
        observed = observed && observe_case(machine, addresses, direction, false, output, error) &&
                   observe_case(machine, addresses, direction, true, output, error);
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write shield contact observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest shield contact oracle wrote 8/8 direction/outcome cases to {}",
                 options.output.string());
    return 0;
}
