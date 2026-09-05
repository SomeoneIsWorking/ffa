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
constexpr std::uint64_t kStepBudget = 200'000;
constexpr std::string_view kSchema  = "ffa.player-attack/v1";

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
    std::uint16_t normal = 0, standing = 0, steerable = 0, gridless = 0, sprite = 0;
    std::uint16_t tile_collision = 0, npc_collision = 0;
    std::uint16_t objects = 0, functions = 0, timers = 0, steps = 0, pointers = 0, streams = 0;
    std::uint16_t frame_table = 0, flags = 0, window_y = 0, oam = 0;
    std::uint16_t bank_stack = 0, bank_pointer = 0, animation = 0;
    std::uint16_t special_timer_init = 0, special_timer_handle = 0, timer_records = 0, timer_start = 0, timer_tick = 0;
    std::uint16_t launch = 0, attack_state = 0, dispatcher = 0, main_state = 0, selected = 0;
    std::uint16_t update_npcs = 0, player_sprite = 0, sound = 0, empty_will_bar = 0, will_bar = 0;
    std::uint16_t equipped_animation = 0, will_charge = 0;
};

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    const auto require = [&](std::string_view name, int bank, std::uint16_t& address) {
        const auto* symbol = symbols.find(name);
        if (!symbol || symbol->bank != bank) {
            error = std::format("player attack oracle requires {} in bank {}", name, bank);
            return false;
        }
        address = symbol->addr;
        return true;
    };
    return require("attackObjectFunctionNormal", 1, addresses.normal) &&
           require("attackObjectFunction03", 1, addresses.standing) &&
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
           require("wPlayerAttackAnimationFrame", 0, addresses.animation) &&
           require("initSpecialAttackTimer", 0, addresses.special_timer_init) &&
           require("wSpecialAttackTimerNumber", 0, addresses.special_timer_handle) &&
           require("wTimers", 0, addresses.timer_records) && require("timerStart", 0, addresses.timer_start) &&
           require("timerCheckExpiredOrTickAllTimers", 0, addresses.timer_tick) &&
           require("gameStateNormal.a_or_b_button", 1, addresses.launch) &&
           require("gameStateAttack", 1, addresses.attack_state) &&
           require("runPlayerAttackObjectFunctions", 1, addresses.dispatcher) &&
           require("wMainGameState", 0, addresses.main_state) && require("wSelectedObjectID", 0, addresses.selected) &&
           require("updateNPCsAndBoss", 0, addresses.update_npcs) &&
           require("playerSpritesLoadPlayerSpriteTiles", 1, addresses.player_sprite) &&
           require("playSFX", 0, addresses.sound) &&
           require("drawEmptyWillBar_trampoline", 0, addresses.empty_will_bar) &&
           require("drawWillBarCharge_trampoline", 0, addresses.will_bar) &&
           require("wEquippedWeaponAnimationType", 0, addresses.equipped_animation) &&
           require("wWillCharge", 0, addresses.will_charge);
}

struct Case {
    std::string id;
    int animation_type = 0x1D;
    int stream_index   = 0;
    int direction      = -1;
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
    result.reserve(4 + 16 * directions.size() * 2 + directions.size() * 4 + 3 + 40 + 20);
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
    for (int stream = 12; stream < 16; ++stream) {
        for (bool accepted : {false, true}) {
            for (int timer : {-1, 0}) {
                result.push_back({.id = std::format("standing-sword-{}-entry-{}-timer-{}", stream, accepted, timer),
                                  .animation_type           = 1,
                                  .stream_index             = stream,
                                  .timer                    = timer,
                                  .entry_collision_succeeds = accepted,
                                  .inputs = std::vector<int>(accepted ? (timer == 0 ? 300 : 96) : 7, 0)});
            }
        }
        result.push_back({.id                 = std::format("standing-sword-{}-continuing-collision-refusal", stream),
                          .animation_type     = 1,
                          .stream_index       = stream,
                          .collision_succeeds = false,
                          .inputs             = std::vector<int>(96, 0)});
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
    int program_step     = 0;
    int sprite_direction = -1, sprite_calls = 0, tile_collision_calls = 0, gridless_calls = 0;
    std::string json() const {
        return std::format(
            "{{\"active\":{},\"function_state\":{},\"speed_timer\":{},\"direction\":{},"
            "\"x\":{},\"y\":{},\"collision_flags\":{},\"sprite_direction\":{},"
            "\"sprite_calls\":{},\"tile_collision_calls\":{},\"gridless_calls\":{},\"program_step\":{}}}",
            function_state != 0, function_state, speed_timer, direction, x, y, collision_flags, sprite_direction,
            sprite_calls, tile_collision_calls, gridless_calls, program_step);
    }
};

class Oracle {
  public:
    Oracle(ffa::gb::Machine& machine, const Addresses& addresses) : machine_(machine), addresses_(addresses) {
        machine_.set_ret_stubs(std::array{addresses_.sprite, addresses_.tile_collision, addresses_.npc_collision,
                                          addresses_.update_npcs, addresses_.player_sprite, addresses_.sound,
                                          addresses_.empty_will_bar, addresses_.will_bar});
        machine_.on_execute([this](std::uint16_t pc, std::uint8_t) { return observe(pc); });
    }
    ~Oracle() { machine_.on_execute({}); }
    Oracle(const Oracle&)            = delete;
    Oracle& operator=(const Oracle&) = delete;

    bool ordinary_lifecycle_metadata(std::string& result, std::string& error) {
        result = "[";
        for (int facing = 0; facing < 4; ++facing) {
            for (bool accepted : {false, true}) {
                if (!ordinary_lifecycle_case("launch", facing, accepted, result, error)) return false;
            }
            for (const auto phase : {"empty", "waiting", "final-retirement"}) {
                if (!ordinary_lifecycle_case(phase, facing, true, result, error)) return false;
            }
        }
        result += ']';
        return true;
    }

    bool special_timer_metadata(std::string& result, std::string& error) {
        reset_machine();
        ffa::gb::Machine::Registers returned;
        const auto call = [&](std::uint16_t address, int argument) {
            auto input = machine_.registers();
            input.af   = static_cast<std::uint16_t>(argument << 8);
            input.sp   = 0xDFF0;
            return machine_.invoke_guest(address, input, kStepBudget, returned, error);
        };
        if (!call(addresses_.special_timer_init, 0)) return false;
        const int handle = read(addresses_.special_timer_handle);
        if (handle >= 16) {
            error = std::format("special timer initialization returned invalid handle {}", handle);
            return false;
        }
        const auto record  = static_cast<std::uint16_t>(addresses_.timer_records + handle * 5);
        const int duration = machine_.peek16(record + 1);
        if (duration == 0 || !call(addresses_.timer_start, handle)) {
            if (error.empty()) error = "special timer initialization returned zero duration";
            return false;
        }
        std::string observations = "[";
        for (int tick = 0; tick <= duration; ++tick) {
            if (tick > 0 && !call(addresses_.timer_tick, 255)) return false;
            if (tick != 0 && tick != duration - 1 && tick != duration) continue;
            if (!call(addresses_.timer_tick, handle)) return false;
            if (observations.size() > 1) observations += ',';
            observations += std::format("{{\"ticks\":{},\"remaining\":{},\"expired\":{}}}", tick,
                                        machine_.peek16(record + 1), (returned.af & 0x80) != 0);
        }
        result = std::format("\"special_duration_ticks\":{},\"special_timer_samples\":{}]", duration, observations);
        return true;
    }

    bool run(const Case& scenario, std::ostream& output, std::string& error) {
        prepare(scenario);
        collision_succeeds_ = scenario.entry_collision_succeeds;
        if (!invoke(addresses_.normal, 0, error)) return false;
        const auto entry           = sample();
        const int expected_state   = scenario.entry_collision_succeeds ? (scenario.animation_type == 1 ? 3 : 8) : 0;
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
            if (scenario.timer >= 0) write(addresses_.timers + slot_, scenario.timer);
        }
        collision_succeeds_ = scenario.collision_succeeds;
        reset_counts();
        output << std::format(
            "{{\"record\":\"case\",\"case_id\":\"{}\",\"kind\":\"{}\",\"animation_type\":{},\"object_slot\":{},"
            "\"stream_index\":{},\"stream_pointer\":{},\"frame_pointer\":{},"
            "\"header_speed_ticks\":{},\"header_collision_flags\":{},\"tile_mapping_pointer\":{},"
            "\"window_y\":{},\"collision_succeeds\":{},\"entry_collision_succeeds\":{},"
            "\"player_x\":{},\"player_y\":{},\"normal_entry\":{},\"initial\":{},"
            "\"input_directions\":{}}}\n",
            scenario.id, scenario.animation_type == 1 ? "standing-sword" : "ice", scenario.animation_type, slot_,
            scenario.stream_index, stream_pointer_, frame_pointer_, read(frame_pointer_), read(frame_pointer_ + 1),
            machine_.peek16(static_cast<std::uint16_t>(frame_pointer_ + 8)), scenario.window_y,
            scenario.collision_succeeds, scenario.entry_collision_succeeds, scenario.player_x, scenario.player_y,
            entry.json(), sample().json(), json_inputs(scenario.inputs));
        for (std::size_t tick = 0; tick < scenario.inputs.size(); ++tick) {
            reset_counts();
            const int function = read(addresses_.functions + slot_);
            if (function != 0) {
                if (function != 3 && function != 8) {
                    error = std::format("{} tick {}: unsupported live function {}", scenario.id, tick, function);
                    return false;
                }
                if (!invoke(function == 3 ? addresses_.standing : addresses_.steerable, scenario.inputs[tick], error))
                    return false;
            }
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
    int slot_                = 0;
    bool collision_succeeds_ = true;
    Observation observed_;
    int dispatcher_calls_ = 0;

    std::string slot_bytes(int address) const {
        std::vector<int> values;
        values.reserve(7);
        for (int slot = 0; slot < 7; ++slot) values.push_back(read(address + slot));
        return json_inputs(values);
    }

    bool ordinary_lifecycle_case(std::string_view phase, int facing, bool accepted, std::string& result,
                                 std::string& error) {
        const int direction = 1 << facing;
        const int stream    = 4 + facing;
        prepare({.id = "ordinary-lifecycle", .animation_type = 1, .stream_index = stream});
        write(addresses_.objects + 4 * 16, direction);
        write(addresses_.selected, slot_);
        write(addresses_.equipped_animation, 1);
        write(addresses_.will_charge, 0);
        const bool launch = phase == "launch";
        write(addresses_.main_state, launch ? 0 : 2);
        if (launch || phase == "empty") {
            write(addresses_.functions + slot_, 0);
            write(addresses_.timers + slot_, 0);
        } else {
            collision_succeeds_ = true;
            if (!invoke(addresses_.normal, 0, error)) return false;
            if (phase == "final-retirement") {
                int terminator_step = 0;
                while (terminator_step < 64 && read(stream_pointer_ + terminator_step * 4) != 0) ++terminator_step;
                if (terminator_step == 64) {
                    error = std::format("ordinary stream {} has no terminator in 64 records", stream);
                    return false;
                }
                write(addresses_.steps + slot_, terminator_step);
                write(addresses_.timers + slot_, 1);
            }
        }
        const auto initial_functions = slot_bytes(addresses_.functions);
        const auto initial_timers    = slot_bytes(addresses_.timers);
        const int initial_step       = read(addresses_.steps + slot_);
        reset_counts();
        dispatcher_calls_   = 0;
        collision_succeeds_ = accepted;
        auto input          = machine_.registers();
        input.bc            = 0x90;
        input.de            = launch ? 0x10 : 0;
        input.sp            = 0xDFF0;
        ffa::gb::Machine::Registers returned;
        if (!machine_.invoke_guest(launch ? addresses_.launch : addresses_.attack_state, input, kStepBudget, returned,
                                   error))
            return false;
        if (result.size() > 1) result += ',';
        result += std::format(
            "{{\"case_id\":\"ordinary-{}-{}-{}\",\"phase\":\"{}\",\"direction\":{},\"collision_succeeds\":{},"
            "\"animation_type\":1,\"stream_index\":{},\"frame_pointer\":{},\"stream_pointer\":{},\"object_slot\":{},"
            "\"initial_main_state\":{},\"initial_functions\":{},\"initial_speed_timers\":{},\"initial_program_step\":{}"
            ","
            "\"held_buttons\":0,\"pressed_buttons\":{},\"main_state\":{},\"functions\":{},\"speed_timers\":{},"
            "\"program_step\":{},\"dispatcher_calls\":{},\"tile_collision_calls\":{},\"sprite_calls\":{}}}",
            phase, direction, accepted, phase, direction, accepted, stream, frame_pointer_, stream_pointer_, slot_,
            launch ? 0 : 2, initial_functions, initial_timers, initial_step, launch ? 16 : 0,
            read(addresses_.main_state), slot_bytes(addresses_.functions), slot_bytes(addresses_.timers),
            read(addresses_.steps + slot_), dispatcher_calls_, observed_.tile_collision_calls, observed_.sprite_calls);
        return true;
    }

    void write(int address, int value) {
        machine_.poke(static_cast<std::uint16_t>(address), static_cast<std::uint8_t>(value));
    }
    int read(int address) const { return machine_.peek(static_cast<std::uint16_t>(address)); }
    void write16(int address, int value) {
        write(address, value);
        write(address + 1, value >> 8);
    }
    int object_address() const { return addresses_.objects + slot_ * 16; }
    void reset_counts() {
        observed_.sprite_calls         = 0;
        observed_.tile_collision_calls = 0;
        observed_.gridless_calls       = 0;
    }

    void reset_machine() {
        for (int address = 0xC000; address < 0xE000; ++address) write(address, 0);
        write(0xFFFF, 0);
        write(0xFF0F, 0);
        write(0xFF40, 0);
        write(addresses_.bank_pointer, addresses_.bank_stack);
        write(addresses_.bank_stack, 1);
        write(0x2100, 1);
    }

    void prepare(const Case& scenario) {
        reset_machine();
        write(addresses_.window_y, scenario.window_y);
        write(addresses_.animation, scenario.animation_type);
        frame_pointer_ =
            machine_.peek16(static_cast<std::uint16_t>(addresses_.frame_table + scenario.animation_type * 2));
        slot_           = read(frame_pointer_ + 3);
        stream_pointer_ = machine_.peek16(static_cast<std::uint16_t>(frame_pointer_ + 10 + scenario.stream_index * 2));
        for (int slot = 0; slot < 20; ++slot) write(addresses_.objects + slot * 16, 0xFF);
        const auto object = object_address();
        write(object, 8);
        write(object + 2, read(frame_pointer_ + 1));
        write(object + 4, 0);
        write(object + 5, 248);
        write16(object + 6, machine_.peek16(static_cast<std::uint16_t>(frame_pointer_ + 8)));
        write16(object + 8, addresses_.oam + slot_ * 8);
        const auto player = addresses_.objects + 4 * 16;
        write(player, 1);
        write(player + 4, scenario.player_y);
        write(player + 5, scenario.player_x);
        write(addresses_.functions + slot_, 1);
        write(addresses_.timers + slot_, 1);
        write16(addresses_.pointers + slot_ * 2, frame_pointer_);
        write16(addresses_.streams + slot_ * 2, stream_pointer_);
        observed_ = {};
    }

    bool invoke(std::uint16_t routine, int input_direction, std::string& error) {
        auto input = machine_.registers();
        input.bc   = static_cast<std::uint16_t>((7 - slot_) << 8 | slot_);
        input.de   = static_cast<std::uint16_t>(input_direction << 8);
        input.sp   = 0xDFF0;
        ffa::gb::Machine::Registers returned;
        return machine_.invoke_guest(routine, input, kStepBudget, returned, error);
    }

    bool observe(std::uint16_t pc) {
        if (pc == addresses_.dispatcher && machine_.rom_bank() == 1) ++dispatcher_calls_;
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
        return pc == addresses_.sprite || pc == addresses_.update_npcs || pc == addresses_.player_sprite ||
               pc == addresses_.sound || pc == addresses_.empty_will_bar || pc == addresses_.will_bar;
    }

    Observation sample() const {
        auto result            = observed_;
        result.function_state  = read(addresses_.functions + slot_);
        result.speed_timer     = read(addresses_.timers + slot_);
        result.program_step    = read(addresses_.steps + slot_);
        result.direction       = read(object_address());
        result.collision_flags = read(object_address() + 2);
        result.x               = read(object_address() + 5);
        result.y               = read(object_address() + 4);
        return result;
    }
};

bool selftest() {
    const auto corpus     = cases();
    std::size_t ice_cases = 0, sword_cases = 0, empty_cases = 0;
    for (const auto& scenario : corpus) {
        ice_cases += scenario.animation_type == 0x1D;
        sword_cases += scenario.animation_type == 1;
        empty_cases += scenario.inputs.empty();
    }
    Observation before;
    const auto first      = before.json();
    before.function_state = 8;
    before.x              = 3;
    before.sprite_calls   = 1;
    if (ice_cases == 0 || sword_cases == 0 || empty_cases != 0 || first == before.json()) {
        lucent::error("oracle", "player attack selftest: scanned {} cases; missing cases or indistinguishable samples",
                      corpus.size());
        return false;
    }
    lucent::info("oracle",
                 "player attack selftest: {} nonempty cases ({} Ice, {} standing sword); active/moved/uploaded sample "
                 "differs from inactive sample; "
                 "guest parity requires ROM run",
                 corpus.size(), ice_cases, sword_cases);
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
    Oracle oracle(machine, addresses);
    std::string timer_metadata;
    if (!oracle.special_timer_metadata(timer_metadata, error)) {
        lucent::error("oracle", "special timer metadata failed: {}", error);
        return 1;
    }
    std::string lifecycle_metadata;
    if (!oracle.ordinary_lifecycle_metadata(lifecycle_metadata, error)) {
        lucent::error("oracle", "ordinary lifecycle metadata failed: {}", error);
        return 1;
    }
    output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\",\"producer\":\"sameboy-byte-identical-guest\","
                          "\"rom_sha1\":\"{}\",\"declared_cases\":{},{},\"ordinary_lifecycle_cases\":{}}}\n",
                          kSchema, loaded.roms->base.sha1, corpus.size(), timer_metadata, lifecycle_metadata);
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
    lucent::info("oracle", "guest player attack oracle wrote {}/{} cases to {}", completed, corpus.size(),
                 options.output.string());
    return 0;
}
