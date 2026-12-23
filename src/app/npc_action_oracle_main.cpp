#include <algorithm>
#include <array>
#include <filesystem>
#include <format>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "hooks/npc_action_fixture.h"
#include "lucent/config.h"
#include "lucent/log.h"
#include "probe/npc_action_trace.h"

namespace {

namespace fs = std::filesystem;

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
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

std::vector<std::uint8_t> actions() {
    std::vector<std::uint8_t> result{0x04, 0x05, 0x0E, 0x0F};
    for (int action = 0x20; action <= 0x3F; ++action) result.push_back(static_cast<std::uint8_t>(action));
    for (int action = 0x44; action <= 0x5F; ++action) result.push_back(static_cast<std::uint8_t>(action));
    for (int action = 0x64; action <= 0x7F; ++action) result.push_back(static_cast<std::uint8_t>(action));
    for (int action = 0x90; action <= 0x9F; ++action) result.push_back(static_cast<std::uint8_t>(action));
    for (int action = 0xB0; action <= 0xBF; ++action) result.push_back(static_cast<std::uint8_t>(action));
    for (int action = 0xC4; action <= 0xDF; ++action) result.push_back(static_cast<std::uint8_t>(action));
    return result;
}

std::vector<std::uint8_t> directions(std::uint8_t action) {
    if (action == 0x04 || action == 0x05) return {1, 2, 4, 8, 5, 6, 9, 10};
    // The highest leap facing north rises further than one room is tall.
    if (action == 0x71) return {1, 2, 8};
    return {1, 2, 4, 8};
}

bool selftest() {
    std::ostringstream output;
    ffa::probe::NpcActionTraceWriter writer(output);
    std::string error;
    ffa::hooks::NpcActionCase allowed{.id        = "90.allowed",
                                      .action    = 0x90,
                                      .collision = ffa::hooks::NpcCollisionOutcome::kAllowed,
                                      .direction = 1,
                                      .source_x  = 80,
                                      .source_y  = 80};
    ffa::hooks::NpcActionCase blocked = allowed;
    blocked.id                        = "90.blocked";
    blocked.collision                 = ffa::hooks::NpcCollisionOutcome::kBlocked;
    ffa::hooks::NpcActionState initial{.action = 0x90, .behavior_delay = 1, .source_x = 80, .source_y = 80};
    ffa::hooks::NpcActionTick tick{.before = initial, .after = initial};
    tick.after.phase       = 1;
    const bool wrote       = writer.write_metadata(ffa::kBaseRom.sha1, 2, error) &&
                             writer.write_case(allowed, initial, error) && writer.write_tick(allowed, tick, error) &&
                             writer.write_case(blocked, initial, error);
    const std::string text = output.str();
    if (!wrote || text.find("allowed") == std::string::npos || text.find("blocked") == std::string::npos ||
        text.find("\"phase\":1") == std::string::npos) {
        lucent::error("oracle", "NPC action trace selftest failed: {}", error);
        return false;
    }
    lucent::info("oracle", "NPC action trace selftest: allowed and blocked classes emitted; changed phase visible");
    return true;
}

std::vector<std::array<std::uint8_t, 2>> source_candidates() {
    constexpr int kRoomWidth  = 160;
    constexpr int kRoomHeight = 128;
    std::vector<std::array<std::uint8_t, 2>> candidates;
    candidates.reserve(kRoomWidth * kRoomHeight);
    for (int y = 0; y < kRoomHeight; ++y)
        for (int x = 0; x < kRoomWidth; ++x)
            candidates.push_back({static_cast<std::uint8_t>(x), static_cast<std::uint8_t>(y)});
    std::ranges::sort(candidates, [](const auto& left, const auto& right) {
        const auto distance = [](const auto& point) {
            const int x = static_cast<int>(point[0]) * 2 - (kRoomWidth - 1);
            const int y = static_cast<int>(point[1]) * 2 - (kRoomHeight - 1);
            return x * x + y * y;
        };
        const int left_distance  = distance(left);
        const int right_distance = distance(right);
        if (left_distance != right_distance) return left_distance < right_distance;
        if (left[1] != right[1]) return left[1] < right[1];
        return left[0] < right[0];
    });
    return candidates;
}

bool choose_source(ffa::gb::Machine& machine, const ffa::gb::Machine::GuestCheckpoint& baseline,
                   ffa::hooks::NpcActionFixture& fixture, std::uint8_t action, std::uint8_t direction,
                   std::uint8_t& source_x, std::uint8_t& source_y, std::string& error) {
    static const auto candidates = source_candidates();
    int unexpected_preflight     = 0;
    int left_room                = 0;
    int timed_out                = 0;
    for (const auto& candidate : candidates) {
        if (!machine.restore_checkpoint(baseline, error)) return false;
        ffa::hooks::NpcActionCase test_case;
        if (!fixture.make_case(action, ffa::hooks::NpcCollisionOutcome::kAllowed, direction, candidate[0], candidate[1],
                               test_case, error) ||
            !fixture.prepare(machine, test_case, error))
            return false;
        ffa::hooks::NpcActionTick tick;
        if (!fixture.tick(machine, 0, tick, error)) return false;
        if (tick.collision_calls > 1) {
            error = std::format("action ${:02x}, direction ${:02x} called collision {} times at source {},{}", action,
                                direction, tick.collision_calls, candidate[0], candidate[1]);
            return false;
        }
        const int expected_preflights = action == 0x0E || action == 0x0F ? 0 : 1;
        if (tick.preflight_present != (expected_preflights != 0) || tick.collision_calls != expected_preflights) {
            ++unexpected_preflight;
            continue;
        }
        auto inside_authored_room = [](const ffa::hooks::NpcActionState& state) {
            const std::uint8_t toggle = state.coordinate_high_bits_toggled ? 0x80 : 0;
            return static_cast<std::uint8_t>(state.source_x ^ toggle) < 160 &&
                   static_cast<std::uint8_t>(state.source_y ^ toggle) < 128;
        };
        bool inside_room = inside_authored_room(tick.after);
        bool complete    = tick.after.action == 0;
        for (int tick_index = 1; tick_index < 1024 && !complete && inside_room; ++tick_index) {
            if (!fixture.tick(machine, tick_index, tick, error)) return false;
            inside_room = inside_authored_room(tick.after);
            complete    = tick.after.action == 0;
        }
        if (complete && inside_room) {
            source_x = candidate[0];
            source_y = candidate[1];
            return true;
        }
        if (!inside_room) ++left_room;
        else ++timed_out;
    }
    error = std::format("no source kept action ${:02x}, direction ${:02x}'s complete path inside one authored room: "
                        "{} candidates examined, {} had unexpected preflights, {} left the room, {} timed out",
                        action, direction, candidates.size(), unexpected_preflight, left_room, timed_out);
    return false;
}

} // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");
    Options options;
    if (!parse_args(argc, argv, options)) return 2;
    if (options.selftest) return selftest() ? 0 : 1;
    if (options.output.empty()) {
        lucent::error("oracle", "--out is required; refusing an unbounded or mixed diagnostic stream");
        return 2;
    }

    ffa::load_dotenv(options.project_dir / ".env");
    const auto loaded = ffa::load_roms(options.project_dir, options.rom);
    if (!loaded.ok) {
        lucent::error("oracle", "{}", loaded.error);
        return 1;
    }
    const ffa::RomSet& roms = *loaded.roms;
    ffa::gb::SymbolTable symbols;
    std::string error;
    if (!symbols.load(options.project_dir / "third_party/FFA-Disassembly/rom.sym", error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }

    ffa::gb::Machine machine;
    if (!machine.load(roms.base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    ffa::hooks::NpcActionFixture fixture;
    if (!fixture.bind(symbols, roms.base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    fixture.install(machine);
    if (!fixture.measure_spawn_object_speed(machine, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    ffa::gb::Machine::GuestCheckpoint baseline;
    if (!machine.capture_checkpoint(baseline, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }

    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (!output) {
        lucent::error("oracle", "cannot write {}", options.output.string());
        return 1;
    }
    const auto action_codes = actions();
    constexpr int kOutcomes = 2;
    ffa::probe::NpcActionTraceWriter writer(output);
    int expected_cases = 0;
    for (const auto action : action_codes) expected_cases += static_cast<int>(directions(action).size()) * kOutcomes;
    if (!writer.write_metadata(roms.base.sha1, expected_cases, error)) return 1;

    for (const std::uint8_t action : action_codes) {
        for (const std::uint8_t direction : directions(action)) {
            std::uint8_t source_x = 0;
            std::uint8_t source_y = 0;
            if (!choose_source(machine, baseline, fixture, action, direction, source_x, source_y, error)) {
                lucent::error("oracle", "{}", error);
                return 1;
            }
            for (const auto outcome :
                 {ffa::hooks::NpcCollisionOutcome::kAllowed, ffa::hooks::NpcCollisionOutcome::kBlocked}) {
                if (!machine.restore_checkpoint(baseline, error)) return 1;
                ffa::hooks::NpcActionCase test_case;
                if (!fixture.make_case(action, outcome, direction, source_x, source_y, test_case, error) ||
                    !fixture.prepare(machine, test_case, error) ||
                    !writer.write_case(test_case, fixture.sample(machine), error)) {
                    lucent::error("oracle", "{}", error);
                    return 1;
                }
                constexpr int kTickLimit = 1024;
                bool complete            = false;
                for (int tick_index = 0; tick_index < kTickLimit; ++tick_index) {
                    ffa::hooks::NpcActionTick tick;
                    if (!fixture.tick(machine, tick_index, tick, error) || !writer.write_tick(test_case, tick, error)) {
                        lucent::error("oracle", "{}", error);
                        return 1;
                    }
                    if (tick.after.action == 0) {
                        complete = true;
                        break;
                    }
                }
                if (!complete) {
                    lucent::error("oracle", "{} did not complete within {} behavior ticks", test_case.id, kTickLimit);
                    return 1;
                }
            }
        }
    }
    lucent::info("oracle", "guest NPC action oracle: {}/{} cases, {} tick transitions -> {}", writer.cases(),
                 expected_cases, writer.ticks(), options.output.string());
    return writer.cases() == static_cast<std::size_t>(expected_cases) ? 0 : 1;
}
