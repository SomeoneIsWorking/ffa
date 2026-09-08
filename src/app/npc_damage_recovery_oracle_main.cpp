#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {
namespace fs                            = std::filesystem;
constexpr std::uint64_t kStepBudget     = 200'000;
constexpr int kObjectSlot               = 7;
constexpr std::uint16_t kSyntheticData  = 0xD000;
constexpr std::uint16_t kSyntheticStats = 0xD020;
constexpr std::string_view kSchema      = "ffa.npc-damage-recovery/v1";

struct Options {
    fs::path project_dir = fs::current_path(), rom, output;
    bool selftest        = false;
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
    std::uint16_t hit = 0, run = 0, recovery = 0, damage = 0, objects = 0, npcs = 0;
    std::uint16_t bank_stack = 0, bank_pointer = 0, collision_direction = 0, pose = 0, sound = 0, random = 0;
    std::array<std::uint16_t, 4> actions{};
};

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& a, std::string& error) {
    const auto require = [&](std::string_view name, int bank, std::uint16_t& address) {
        const auto* symbol = symbols.find(name);
        if (!symbol || symbol->bank != bank) {
            error = std::format("NPC damage recovery oracle requires {} in bank {}", name, bank);
            return false;
        }
        address = symbol->addr;
        return true;
    };
    return require("processHitNpc", 3, a.hit) && require("npcRunBehavior", 3, a.run) &&
           require("npcDamageKnockback", 3, a.recovery) && require("damageNpc", 3, a.damage) &&
           require("wObjectRuntimeData", 0, a.objects) && require("wNpcRuntimeData", 0, a.npcs) &&
           require("wBankStack", 0, a.bank_stack) && require("hBankStackPointer", 0, a.bank_pointer) &&
           require("checkObjectsCollisionDirection", 0, a.collision_direction) &&
           require("setMetaspriteForObject", 0, a.pose) && require("playSFX", 0, a.sound) &&
           require("getRandomByte", 0, a.random) && require("npcDeathAction", 3, a.actions[0]) &&
           require("npcStepBackward", 3, a.actions[1]) && require("npcWalkInPlace2", 3, a.actions[2]) &&
           require("call_03_507d", 3, a.actions[3]);
}

struct State {
    int behavior = 5, action = 1, speed = 1, saved_speed = 5, delay = 1, timer = 45;
    int pending_damage = 0x8003, hp = 8, direction = 0x91, collision_flags = 0x19, source_collision_flags = 0x91;
    int x = 65, y = 67;
    std::string json() const {
        return std::format("{{\"behavior\":{},\"action\":{},\"speed\":{},\"saved_speed\":{},\"delay\":{},"
                           "\"timer\":{},\"pending_damage\":{},\"hp\":{},\"direction\":{},"
                           "\"collision_flags\":{},\"source_collision_flags\":{},\"x\":{},\"y\":{}}}",
                           behavior, action, speed, saved_speed, delay, timer, pending_damage, hp, direction,
                           collision_flags, source_collision_flags, x, y);
    }
};

struct Case {
    std::string id;
    bool entry              = false;
    int collision_direction = 1;
    State initial;
};

std::vector<Case> cases() {
    std::vector<Case> result;
    for (int behavior : {0, 5, 31, 32}) {
        for (int flags : {0x91, 0xA9, 0xA8}) {
            for (int speed : {0, 3, 7}) {
                for (int direction : {1, 2, 4, 8}) {
                    State state;
                    state.behavior        = behavior;
                    state.collision_flags = flags;
                    state.speed           = speed;
                    state.saved_speed     = 9;
                    state.delay           = 2;
                    state.timer           = 0;
                    result.push_back(
                        {std::format("entry-{}-{}-{}-{}", behavior, flags, speed, direction), true, direction, state});
                }
            }
        }
    }
    for (int timer : {60, 45, 44, 43, 1, 0}) {
        for (int speed : {0, 1, 2, 7, 64}) {
            for (int saved : {0, 5}) {
                for (int behavior : {0, 5, 32}) {
                    for (int pending : {0, 3, 0x8000, 0x8003, 0x8008, 0x8010}) {
                        State state;
                        state.timer          = timer;
                        state.speed          = speed;
                        state.saved_speed    = saved;
                        state.behavior       = behavior;
                        state.pending_damage = pending;
                        result.push_back({std::format("tick-{}-{}-{}-{}-{}", timer, speed, saved, behavior, pending),
                                          false, 1, state});
                    }
                }
            }
        }
    }
    for (int delay : {0, 2}) {
        for (int timer : {44, 1}) {
            State state;
            state.delay = delay;
            state.timer = timer;
            result.push_back({std::format("waiting-{}-{}", delay, timer), false, 1, state});
        }
    }
    for (int source : {0x91, 0xA9, 0xB5}) {
        for (int live : {0x19, 0x1A, 0x15}) {
            State state;
            state.timer                  = 1;
            state.source_collision_flags = source;
            state.collision_flags        = live;
            result.push_back({std::format("restoration-{}-{}", source, live), false, 1, state});
        }
    }
    for (int direction : {1, 2, 4, 8}) {
        State state;
        state.timer     = 44;
        state.direction = direction;
        result.push_back({std::format("reverse-{}", direction), false, 1, state});
    }
    return result;
}

class Oracle {
  public:
    Oracle(ffa::gb::Machine& machine, const Addresses& addresses) : machine_(machine), a_(addresses) {
        std::vector<std::uint16_t> stubs{a_.collision_direction, a_.pose, a_.sound, a_.random};
        stubs.insert(stubs.end(), a_.actions.begin(), a_.actions.end());
        machine_.set_ret_stubs(stubs);
        machine_.on_execute([this](std::uint16_t pc, std::uint8_t) { return observe(pc); });
    }
    ~Oracle() { machine_.on_execute({}); }
    Oracle(const Oracle&)            = delete;
    Oracle& operator=(const Oracle&) = delete;

    bool run(const Case& scenario, std::ostream& output, std::string& error) {
        prepare(scenario);
        // 03:405e is the LD HL,$0004 immediately after CALL NZ,npcDamageKnockback.
        // Validate its instruction bytes before using this source-level observation seam.
        if (read(a_.run + 0x14) != 0x21 || machine_.peek16(a_.run + 0x15) != 4) {
            error = "npcRunBehavior post-recovery observation instruction does not match the source";
            return false;
        }
        auto input = machine_.registers();
        input.hl   = a_.npcs;
        input.de   = a_.npcs;
        input.bc   = 0x0507; // Attack object5 collides with NPC object7.
        input.sp   = 0xDFF0;
        ffa::gb::Machine::Registers returned;
        if (!machine_.invoke_guest(scenario.entry ? a_.hit : a_.run, input, kStepBudget, returned, error)) return false;
        const bool due = !scenario.entry && scenario.initial.delay == 1;
        if (boundary_count_ != (due ? 1 : 0)) {
            error = std::format("{}: {} recovery boundaries observed; expected {}", scenario.id, boundary_count_,
                                due ? 1 : 0);
            return false;
        }
        const auto after = due ? *boundary_ : sample();
        output << std::format(
            "{{\"record\":\"case\",\"case_id\":\"{}\",\"kind\":\"{}\","
            "\"collision_direction\":{},\"initial\":{},\"sample\":{},\"due\":{},"
            "\"recovery_calls\":{},\"damage_calls\":{},\"boundary_count\":{},\"sfx_calls\":{},\"last_sfx\":{}}}\n",
            scenario.id, scenario.entry ? "entry" : "tick", scenario.collision_direction, scenario.initial.json(),
            after.json(), due, recovery_calls_, damage_calls_, boundary_count_, sfx_calls_, last_sfx_);
        return static_cast<bool>(output);
    }

  private:
    ffa::gb::Machine& machine_;
    const Addresses& a_;
    int collision_direction_ = 1;
    int boundary_count_ = 0, recovery_calls_ = 0, damage_calls_ = 0;
    int sfx_calls_ = 0, last_sfx_ = -1;
    std::optional<State> boundary_;

    int read(int address) const { return machine_.peek(static_cast<std::uint16_t>(address)); }
    void write(int address, int value) {
        machine_.poke(static_cast<std::uint16_t>(address), static_cast<std::uint8_t>(value));
    }
    void write16(int address, int value) {
        write(address, value);
        write(address + 1, value >> 8);
    }
    int object() const { return a_.objects + kObjectSlot * 16; }

    void prepare(const Case& scenario) {
        for (int address = 0xC000; address < 0xE000; ++address) write(address, 0);
        write(0xFFFF, 0);
        write(0xFF0F, 0);
        write(0xFF40, 0);
        write(a_.bank_pointer, a_.bank_stack);
        write(a_.bank_stack, 3);
        write(0x2100, 3);
        for (int slot = 0; slot < 20; ++slot) write(a_.objects + slot * 16, 0xFF);
        for (int slot = 0; slot < 8; ++slot) write(a_.npcs + slot * 24, 0xFF);
        const auto& state = scenario.initial;
        write(object(), state.direction);
        write(object() + 2, state.collision_flags);
        write(object() + 4, state.y);
        write(object() + 5, state.x);
        write16(object() + 8, 0xD100); // Private synthetic OAM storage for the real position update.
        write(a_.npcs, kObjectSlot);
        write(a_.npcs + 1, state.delay);
        write(a_.npcs + 2, state.speed);
        write(a_.npcs + 4, state.behavior);
        write(a_.npcs + 5, state.action);
        write(a_.npcs + 8, state.timer);
        write(a_.npcs + 9, state.saved_speed);
        write16(a_.npcs + 12, state.hp);
        write16(a_.npcs + 14, state.pending_damage);
        write16(a_.npcs + 16, kSyntheticStats);
        write16(a_.npcs + 18, kSyntheticData);
        write(kSyntheticData, state.source_collision_flags);
        collision_direction_ = scenario.collision_direction;
        boundary_count_ = recovery_calls_ = damage_calls_ = 0;
        sfx_calls_                                        = 0;
        last_sfx_                                         = -1;
        boundary_.reset();
    }

    State sample() const {
        State state;
        state.behavior               = read(a_.npcs + 4);
        state.action                 = read(a_.npcs + 5);
        state.speed                  = read(a_.npcs + 2);
        state.saved_speed            = read(a_.npcs + 9);
        state.delay                  = read(a_.npcs + 1);
        state.timer                  = read(a_.npcs + 8);
        state.hp                     = machine_.peek16(a_.npcs + 12);
        state.pending_damage         = machine_.peek16(a_.npcs + 14);
        state.direction              = read(object());
        state.collision_flags        = read(object() + 2);
        state.source_collision_flags = read(kSyntheticData);
        state.x                      = read(object() + 5);
        state.y                      = read(object() + 4);
        return state;
    }

    bool observe(std::uint16_t pc) {
        if (pc == a_.sound) {
            ++sfx_calls_;
            last_sfx_ = machine_.registers().a();
        }
        if (machine_.rom_bank() == 3) {
            if (pc == a_.run + 0x14) {
                ++boundary_count_;
                boundary_ = sample();
            }
            if (pc == a_.recovery) ++recovery_calls_;
            if (pc == a_.damage) ++damage_calls_;
            for (const auto action : a_.actions) {
                if (pc == action) {
                    auto registers = machine_.registers();
                    registers.af   = 0x0100; // Out-of-scope action remains active after the recovery snapshot.
                    machine_.set_registers(registers);
                }
            }
        }
        if (pc == a_.collision_direction || pc == a_.random) {
            auto registers = machine_.registers();
            registers.af   = static_cast<std::uint16_t>((pc == a_.random ? 0 : collision_direction_) << 8);
            machine_.set_registers(registers);
        }
        return false;
    }
};

bool selftest() {
    const auto corpus   = cases();
    std::size_t entries = 0, ticks = 0;
    for (const auto& scenario : corpus) {
        if (scenario.id.empty()) return false;
        entries += scenario.entry;
        ticks += !scenario.entry;
    }
    State first;
    const State equal  = first;
    bool distinguished = first.json() == equal.json();
    for (const auto member :
         {&State::saved_speed, &State::timer, &State::pending_damage, &State::hp, &State::collision_flags}) {
        State changed = first;
        changed.*member ^= 1;
        distinguished &= first.json() != changed.json();
    }
    if (entries == 0 || ticks == 0 || !distinguished) {
        lucent::error("oracle", "selftest scanned {} cases: missing a case class or indistinguishable recovery state",
                      corpus.size());
        return false;
    }
    lucent::info("oracle",
                 "NPC damage recovery selftest: {} entry and {} tick cases; equal state accepted and five changed "
                 "fields distinguished; real guest parity requires ROM",
                 entries, ticks);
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
    Addresses addresses;
    ffa::gb::SymbolTable symbols;
    ffa::gb::Machine machine;
    if (!symbols.load(options.project_dir / "third_party/FFA-Disassembly/rom.sym", error) ||
        !bind_addresses(symbols, addresses, error) || !machine.load(loaded.roms->base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    const auto corpus = cases();
    output << std::format(
        "{{\"record\":\"metadata\",\"schema\":\"{}\",\"rom_sha1\":\"{}\",\"declared_cases\":{},"
        "\"entry_address\":{},\"tick_address\":{},\"tick_sample_address\":{},\"npc_object_slot\":{}}}\n",
        kSchema, loaded.roms->base.sha1, corpus.size(), addresses.hit, addresses.run, addresses.run + 0x14,
        kObjectSlot);
    Oracle oracle(machine, addresses);
    std::size_t completed = 0;
    for (const auto& scenario : corpus) {
        if (!output || !oracle.run(scenario, output, error)) {
            lucent::error("oracle", "{}/{} cases observed: {}: {}", completed, corpus.size(), scenario.id,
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
    lucent::info("oracle", "NPC damage recovery guest oracle wrote {}/{} cases to {}", completed, corpus.size(),
                 options.output.string());
    return 0;
}
