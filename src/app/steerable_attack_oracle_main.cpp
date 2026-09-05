#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <sstream>
#include <string>
#include <string_view>
#include <vector>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {
namespace fs                        = std::filesystem;
constexpr std::uint8_t kAnimation   = 0x1D;
constexpr std::uint8_t kSlot        = 5;
constexpr std::uint64_t kStepBudget = 200'000;
constexpr std::string_view kSchema  = "ffa.steerable-attack/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

bool parse_args(int argc, char** argv, Options& options) {
    for (int index = 1; index < argc; ++index) {
        const std::string_view argument = argv[index];
        if (argument == "--selftest") {
            options.selftest = true;
            continue;
        }
        fs::path* destination = nullptr;
        if (argument == "--project-dir") destination = &options.project_dir;
        else if (argument == "--rom") destination = &options.rom;
        else if (argument == "--out") destination = &options.output;
        if (!destination || ++index == argc) {
            lucent::error("oracle", "unknown or incomplete argument {}", argument);
            return false;
        }
        *destination = argv[index];
    }
    return true;
}

struct Addresses {
    std::uint16_t normal = 0, steerable = 0, gridless = 0, sprite = 0;
    std::uint16_t tile_collision = 0, npc_collision = 0;
    std::uint16_t objects = 0, functions = 0, timers = 0, steps = 0, pointers = 0, streams = 0;
    std::uint16_t frame_table = 0, flags = 0, window_y = 0, oam = 0;
    std::uint16_t bank_stack = 0, bank_pointer = 0, animation = 0;
};

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    const auto require = [&](std::string_view name, int bank, std::uint16_t& address) {
        const auto* symbol = symbols.find(name);
        if (!symbol || symbol->bank != bank) {
            error = std::format("steerable oracle requires {} in bank {}", name, bank);
            return false;
        }
        address = symbol->addr;
        return true;
    };
    return require("attackObjectFunctionNormal", 1, addresses.normal) &&
           require("attackObjectFunction08", 1, addresses.steerable) &&
           require("moveGridlessObject", 0, addresses.gridless) &&
           require("playerSpritesLoadAttackSpriteTiles", 1, addresses.sprite) &&
           require("checkProjectileTileCollisions", 0, addresses.tile_collision) &&
           require("checkNpcsForCollisions_trampoline", 0, addresses.npc_collision) &&
           require("wObjectRuntimeData", 0, addresses.objects) &&
           require("wAttackFrameFunctions", 0, addresses.functions) &&
           require("wAttackFrameSpeedTimers", 0, addresses.timers) &&
           require("wAttackFrameSteps", 0, addresses.steps) && require("wAttackFramePointers", 0, addresses.pointers) &&
           require("wAttackFrameTypePointers", 0, addresses.streams) &&
           require("attackFrames", 1, addresses.frame_table) && require("wMainGameStateFlags", 0, addresses.flags) &&
           require("wVideoWY", 0, addresses.window_y) && require("wOAMBuffer", 0, addresses.oam) &&
           require("wBankStack", 0, addresses.bank_stack) && require("hBankStackPointer", 0, addresses.bank_pointer) &&
           require("wPlayerAttackAnimationFrame", 0, addresses.animation);
}

struct Case {
    std::string id;
    int stream_index = 0;
    int direction    = -1;
    int x = -1, y = -1;
    int timer                     = -1;
    int window_y                  = 128;
    bool collision_succeeds       = true;
    bool entry_collision_succeeds = true;
    int player_x = 64, player_y = 64;
    std::vector<int> inputs;
};

std::vector<Case> cases() {
    constexpr std::array directions{1, 2, 4, 8, 5, 6, 10, 9};
    std::vector<Case> result;
    result.reserve(4 + 16 * directions.size() * 2 + directions.size() * 4 + 3 + 40);
    for (int stream = 0; stream < 4; ++stream)
        result.push_back(
            {.id = std::format("source-entry-{}", stream), .stream_index = stream, .inputs = {0, 0, 0, 0, 0, 0, 0}});
    for (int input = 0; input < 16; ++input) {
        for (int direction : directions) {
            for (bool accepted : {false, true}) {
                result.push_back({.id = std::format("input-{}-retained-{}-collision-{}", input, direction, accepted),
                                  .direction          = direction,
                                  .x                  = 64,
                                  .y                  = 64,
                                  .collision_succeeds = accepted,
                                  .inputs             = std::vector<int>(7, input)});
            }
        }
    }
    for (int direction : directions) {
        for (const auto& point :
             std::array{std::array{0, 0}, std::array{160, 136}, std::array{255, 255}, std::array{159, 135}}) {
            result.push_back({.id        = std::format("edge-{}-{}-{}", direction, point[0], point[1]),
                              .direction = direction,
                              .x         = point[0],
                              .y         = point[1],
                              .timer     = 1,
                              .inputs    = std::vector<int>(7, direction)});
        }
    }
    result.push_back({.id = "changing-held-input", .inputs = {1, 5, 5, 0, 2, 2, 0, 6, 6, 0, 9, 9, 0, 0, 0}});
    result.push_back({.id = "timer-zero-wrap", .direction = 1, .timer = 0, .inputs = {2, 4, 8}});
    result.push_back(
        {.id = "lower-window-edge", .direction = 8, .x = 64, .y = 87, .timer = 1, .window_y = 80, .inputs = {8}});
    for (int stream = 0; stream < 4; ++stream) {
        for (bool accepted : {false, true}) {
            for (const auto& point : std::array{std::array{64, 64}, std::array{0, 0}, std::array{255, 255},
                                                std::array{160, 136}, std::array{159, 135}}) {
                result.push_back(
                    {.id = std::format("entry-{}-collision-{}-player-{}-{}", stream, accepted, point[0], point[1]),
                     .stream_index             = stream,
                     .entry_collision_succeeds = accepted,
                     .player_x                 = point[0],
                     .player_y                 = point[1],
                     .inputs                   = std::vector<int>(7, 0)});
            }
        }
    }
    return result;
}

std::string json_inputs(const std::vector<int>& values) {
    std::string result = "[";
    for (int value : values) {
        if (result.size() > 1) result += ',';
        result += std::to_string(value);
    }
    return result + ']';
}

struct Observation {
    int function_state = 0, speed_timer = 0, direction = 0, x = 0, y = 0, collision_flags = 0;
    int sprite_direction = -1, sprite_calls = 0, tile_collision_calls = 0, gridless_calls = 0;
    std::string json() const {
        return std::format("{{\"active\":{},\"function_state\":{},\"speed_timer\":{},\"direction\":{},"
                           "\"x\":{},\"y\":{},\"collision_flags\":{},\"sprite_direction\":{},"
                           "\"sprite_calls\":{},\"tile_collision_calls\":{},\"gridless_calls\":{}}}",
                           function_state != 0, function_state, speed_timer, direction, x, y, collision_flags,
                           sprite_direction, sprite_calls, tile_collision_calls, gridless_calls);
    }
};

class Oracle {
  public:
    Oracle(ffa::gb::Machine& machine, const Addresses& addresses) : machine_(machine), addresses_(addresses) {
        machine_.set_ret_stubs(std::array{addresses_.sprite, addresses_.tile_collision, addresses_.npc_collision});
        machine_.on_execute([this](std::uint16_t pc, std::uint8_t) { return observe(pc); });
    }
    ~Oracle() { machine_.on_execute({}); }
    Oracle(const Oracle&)            = delete;
    Oracle& operator=(const Oracle&) = delete;

    bool run(const Case& scenario, std::ostream& output, std::string& error) {
        prepare(scenario);
        collision_succeeds_ = scenario.entry_collision_succeeds;
        if (!invoke(addresses_.normal, 0, error)) return false;
        const auto entry           = sample();
        const int expected_state   = scenario.entry_collision_succeeds ? 8 : 0;
        const int expected_sprites = scenario.entry_collision_succeeds ? 1 : 0;
        if (entry.function_state != expected_state || entry.sprite_calls != expected_sprites ||
            entry.gridless_calls != 1 || entry.tile_collision_calls != 1) {
            error = std::format("{}: source normal entry did not complete collision verdict {}: {}", scenario.id,
                                scenario.entry_collision_succeeds, entry.json());
            return false;
        }
        const auto object = object_address();
        if (entry.function_state != 0) {
            if (scenario.direction >= 0) write(object, scenario.direction);
            if (scenario.x >= 0) write(object + 5, scenario.x);
            if (scenario.y >= 0) write(object + 4, scenario.y);
            if (scenario.timer >= 0) write(addresses_.timers + kSlot, scenario.timer);
        }
        collision_succeeds_ = scenario.collision_succeeds;
        reset_counts();
        output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"animation_type\":{},"
                              "\"stream_index\":{},\"stream_pointer\":{},\"frame_pointer\":{},"
                              "\"window_y\":{},\"collision_succeeds\":{},\"entry_collision_succeeds\":{},"
                              "\"player_x\":{},\"player_y\":{},\"normal_entry\":{},\"initial\":{},"
                              "\"input_directions\":{}}}\n",
                              scenario.id, kAnimation, scenario.stream_index, stream_pointer_, frame_pointer_,
                              scenario.window_y, scenario.collision_succeeds, scenario.entry_collision_succeeds,
                              scenario.player_x, scenario.player_y, entry.json(), sample().json(),
                              json_inputs(scenario.inputs));
        for (std::size_t tick = 0; tick < scenario.inputs.size(); ++tick) {
            reset_counts();
            if (read(addresses_.functions + kSlot) != 0 && !invoke(addresses_.steerable, scenario.inputs[tick], error))
                return false;
            output << std::format("{{\"record\":\"tick\",\"case_id\":\"{}\",\"tick\":{},"
                                  "\"input_direction\":{},\"sample\":{}}}\n",
                                  scenario.id, tick, scenario.inputs[tick], sample().json());
        }
        return static_cast<bool>(output);
    }

  private:
    ffa::gb::Machine& machine_;
    const Addresses& addresses_;
    std::uint16_t frame_pointer_ = 0, stream_pointer_ = 0;
    bool collision_succeeds_ = true;
    Observation observed_;

    void write(int address, int value) {
        machine_.poke(static_cast<std::uint16_t>(address), static_cast<std::uint8_t>(value));
    }
    int read(int address) const { return machine_.peek(static_cast<std::uint16_t>(address)); }
    void write16(int address, int value) {
        write(address, value);
        write(address + 1, value >> 8);
    }
    int object_address() const { return addresses_.objects + kSlot * 16; }
    void reset_counts() {
        observed_.sprite_calls         = 0;
        observed_.tile_collision_calls = 0;
        observed_.gridless_calls       = 0;
    }

    void prepare(const Case& scenario) {
        for (int address = 0xC000; address < 0xE000; ++address) write(address, 0);
        write(0xFFFF, 0);
        write(0xFF0F, 0);
        write(0xFF40, 0);
        write(addresses_.bank_pointer, addresses_.bank_stack);
        write(addresses_.bank_stack, 1);
        write(0x2100, 1);
        write(addresses_.window_y, scenario.window_y);
        write(addresses_.animation, kAnimation);
        frame_pointer_  = machine_.peek16(static_cast<std::uint16_t>(addresses_.frame_table + kAnimation * 2));
        stream_pointer_ = machine_.peek16(static_cast<std::uint16_t>(frame_pointer_ + 10 + scenario.stream_index * 2));
        for (int slot = 0; slot < 20; ++slot) write(addresses_.objects + slot * 16, 0xFF);
        const auto object = object_address();
        write(object, 8);
        write(object + 2, read(frame_pointer_ + 1));
        write(object + 4, 0);
        write(object + 5, 248);
        write16(object + 6, machine_.peek16(static_cast<std::uint16_t>(frame_pointer_ + 8)));
        write16(object + 8, addresses_.oam + kSlot * 8);
        const auto player = addresses_.objects + 4 * 16;
        write(player, 1);
        write(player + 4, scenario.player_y);
        write(player + 5, scenario.player_x);
        write(addresses_.functions + kSlot, 1);
        write(addresses_.timers + kSlot, 1);
        write16(addresses_.pointers + kSlot * 2, frame_pointer_);
        write16(addresses_.streams + kSlot * 2, stream_pointer_);
        observed_ = {};
    }

    bool invoke(std::uint16_t routine, int input_direction, std::string& error) {
        auto input = machine_.registers();
        input.bc   = static_cast<std::uint16_t>((7 - kSlot) << 8 | kSlot);
        input.de   = static_cast<std::uint16_t>(input_direction << 8);
        input.sp   = 0xDFF0;
        ffa::gb::Machine::Registers returned;
        return machine_.invoke_guest(routine, input, kStepBudget, returned, error);
    }

    bool observe(std::uint16_t pc) {
        if (pc == addresses_.gridless) ++observed_.gridless_calls;
        if (pc == addresses_.sprite && machine_.rom_bank() == 1) {
            ++observed_.sprite_calls;
            observed_.sprite_direction = machine_.registers().a();
        }
        if (pc == addresses_.tile_collision || pc == addresses_.npc_collision) {
            const bool tile = pc == addresses_.tile_collision;
            if (tile) ++observed_.tile_collision_calls;
            auto registers = machine_.registers();
            // The environment supplies only the external collision verdict; a clear tile's
            // attribute zero runs the guest's own attackTileNop through its bank trampoline.
            registers.af = static_cast<std::uint16_t>((!tile || !collision_succeeds_) ? 0x80 : 0);
            machine_.set_registers(registers);
            return true;
        }
        return pc == addresses_.sprite;
    }

    Observation sample() const {
        auto result            = observed_;
        result.function_state  = read(addresses_.functions + kSlot);
        result.speed_timer     = read(addresses_.timers + kSlot);
        result.direction       = read(object_address());
        result.collision_flags = read(object_address() + 2);
        result.x               = read(object_address() + 5);
        result.y               = read(object_address() + 4);
        return result;
    }
};

bool selftest() {
    const auto corpus = cases();
    Observation before;
    const auto first      = before.json();
    before.function_state = 8;
    before.x              = 3;
    before.sprite_calls   = 1;
    if (corpus.empty() || corpus.front().inputs.empty() || first == before.json()) {
        lucent::error("oracle", "steerable selftest: scanned {} cases; missing cases or indistinguishable samples",
                      corpus.size());
        return false;
    }
    lucent::info("oracle",
                 "steerable selftest: {} nonempty cases; active/moved/uploaded sample differs from inactive sample; "
                 "guest parity requires ROM run",
                 corpus.size());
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
    std::string error;
    ffa::gb::SymbolTable symbols;
    Addresses addresses;
    ffa::gb::Machine machine;
    if (!symbols.load(options.project_dir / "third_party/FFA-Disassembly/rom.sym", error) ||
        !bind_addresses(symbols, addresses, error) || !machine.load(loaded.roms->base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    const auto corpus = cases();
    machine.poke(0x2100, 1);
    const auto frame_pointer = machine.peek16(static_cast<std::uint16_t>(addresses.frame_table + kAnimation * 2));
    output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\",\"producer\":\"sameboy-byte-identical-guest\","
                          "\"rom_sha1\":\"{}\",\"declared_cases\":{},\"animation_type\":{},\"object_slot\":{},"
                          "\"frame_pointer\":{},\"header_speed_ticks\":{},\"header_collision_flags\":{},"
                          "\"tile_mapping_pointer\":{}}}\n",
                          kSchema, loaded.roms->base.sha1, corpus.size(), kAnimation, kSlot, frame_pointer,
                          machine.peek(frame_pointer), machine.peek(static_cast<std::uint16_t>(frame_pointer + 1)),
                          machine.peek16(static_cast<std::uint16_t>(frame_pointer + 8)));
    Oracle oracle(machine, addresses);
    std::size_t completed = 0;
    for (const auto& scenario : corpus) {
        if (!output || !oracle.run(scenario, output, error)) {
            lucent::error("oracle", "{}/{} cases observed: {}", completed, corpus.size(),
                          error.empty() ? "output write failed" : error);
            return 1;
        }
        ++completed;
    }
    output.close();
    if (!output) {
        lucent::error("oracle", "failed to finish {}", options.output.string());
        return 1;
    }
    lucent::info("oracle", "guest steerable oracle wrote {}/{} cases to {}", completed, corpus.size(),
                 options.output.string());
    return 0;
}
