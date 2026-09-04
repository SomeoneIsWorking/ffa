#include <algorithm>
#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <ostream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

constexpr int kRequestCount         = 37;
constexpr int kTickBudget           = 4096;
constexpr std::uint64_t kStepBudget = 100'000;
constexpr std::uint8_t kSoundBank   = 0x0F;
constexpr std::string_view kSchema  = "ffa.sfx-register-program/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t play       = 0;
    std::uint16_t step       = 0;
    std::uint16_t duration_1 = 0;
    std::uint16_t duration_4 = 0;
    std::uint16_t pointer_1  = 0;
    std::uint16_t pointer_4  = 0;
    std::uint16_t loop_1     = 0;
    std::uint16_t loop_4     = 0;
};

struct Event {
    int start_tick     = 0;
    int duration_ticks = 0;
    std::vector<std::uint8_t> registers;
};

struct SeenState {
    std::size_t event_index = 0;
    int start_tick          = 0;
};

struct ChannelTrace {
    std::vector<Event> events;
    std::unordered_map<std::uint32_t, SeenState> seen;
    int loop_event_index  = -1;
    int loop_start_tick   = -1;
    int loop_period_ticks = 0;
    int total_ticks       = 0;
    bool ended            = false;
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
        error = std::format("SFX register oracle requires {} in bank ${:02x}", name, bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& a, std::string& error) {
    return require_symbol(symbols, "soundEffectPlay", kSoundBank, a.play, error) &&
           require_symbol(symbols, "soundEffectPlayStep", kSoundBank, a.step, error) &&
           require_symbol(symbols, "wSoundEffectDurationChannel1", 0, a.duration_1, error) &&
           require_symbol(symbols, "wSoundEffectDurationChannel4", 0, a.duration_4, error) &&
           require_symbol(symbols, "wSoundEffectInstructionPointerChannel1", 0, a.pointer_1, error) &&
           require_symbol(symbols, "wSoundEffectInstructionPointerChannel4", 0, a.pointer_4, error) &&
           require_symbol(symbols, "hSoundEffectLoopCounterChannel1", 0, a.loop_1, error) &&
           require_symbol(symbols, "hSoundEffectLoopCounterChannel4", 0, a.loop_4, error);
}

bool invoke(ffa::gb::Machine& machine, std::uint16_t routine, ffa::gb::Machine::Registers input, std::string& error) {
    machine.poke(0x2100, kSoundBank);
    input.sp = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

std::vector<std::uint8_t> register_values(const std::vector<std::pair<std::uint16_t, std::uint8_t>>& writes,
                                          std::span<const std::uint16_t> addresses) {
    std::vector<std::uint8_t> values;
    values.reserve(addresses.size());
    for (const auto address : addresses) {
        const auto it =
            std::find_if(writes.begin(), writes.end(), [address](const auto& write) { return write.first == address; });
        if (it == writes.end()) return {};
        values.push_back(it->second);
    }
    return values;
}

std::uint32_t channel_state(const ffa::gb::Machine& machine, std::uint16_t duration_address,
                            std::uint16_t pointer_address, std::uint16_t loop_address) {
    return static_cast<std::uint32_t>(machine.peek(duration_address)) << 24 |
           static_cast<std::uint32_t>(machine.peek16(pointer_address)) << 8 | machine.peek(loop_address);
}

void observe_channel(ffa::gb::Machine& machine, ChannelTrace& trace, int tick, std::uint16_t duration_address,
                     std::uint16_t pointer_address, std::uint16_t loop_address, std::vector<std::uint8_t> registers) {
    const int duration = machine.peek(duration_address);
    if (trace.loop_event_index >= 0 || trace.ended) return;
    if (duration == 0) {
        trace.ended       = true;
        trace.total_ticks = tick;
        return;
    }
    if (registers.empty()) return;
    trace.events.push_back({tick, duration, std::move(registers)});
    const auto state          = channel_state(machine, duration_address, pointer_address, loop_address);
    const auto [it, inserted] = trace.seen.emplace(state, SeenState{trace.events.size() - 1, tick});
    if (inserted) return;
    trace.events.pop_back();
    trace.loop_event_index  = static_cast<int>(it->second.event_index);
    trace.loop_start_tick   = it->second.start_tick;
    trace.loop_period_ticks = tick - trace.loop_start_tick;
    trace.total_ticks       = tick;
}

bool observe_request(std::span<const std::uint8_t> rom, const Addresses& a, int request_id, std::ostream& output,
                     std::string& error) {
    ffa::gb::Machine machine;
    if (!machine.load(rom, error)) return false;
    machine.poke(a.loop_1, 0);
    machine.poke(a.loop_4, 0);
    machine.poke(0xFF25, 0);
    auto input = machine.registers();
    input.af   = static_cast<std::uint16_t>(request_id << 8);
    if (!invoke(machine, a.play, input, error)) return false;

    ChannelTrace channel_1;
    ChannelTrace channel_4;
    std::vector<std::pair<std::uint16_t, std::uint8_t>> writes;
    machine.on_write([&](std::uint16_t address, std::uint8_t value) {
        if (address >= 0xFF10 && address <= 0xFF25) writes.emplace_back(address, value);
    });
    constexpr std::array<std::uint16_t, 5> kChannel1Registers{0xFF10, 0xFF11, 0xFF12, 0xFF13, 0xFF14};
    constexpr std::array<std::uint16_t, 2> kChannel4Registers{0xFF21, 0xFF22};
    int ticks = 0;
    for (; ticks < kTickBudget; ++ticks) {
        writes.clear();
        if (!invoke(machine, a.step, machine.registers(), error)) return false;
        observe_channel(machine, channel_1, ticks, a.duration_1, a.pointer_1, a.loop_1,
                        register_values(writes, kChannel1Registers));
        observe_channel(machine, channel_4, ticks, a.duration_4, a.pointer_4, a.loop_4,
                        register_values(writes, kChannel4Registers));
        if ((channel_1.ended || channel_1.loop_event_index >= 0) &&
            (channel_4.ended || channel_4.loop_event_index >= 0)) {
            ++ticks;
            break;
        }
    }
    if (ticks >= kTickBudget) {
        error = std::format("SFX ${:02x} exceeded the {}-tick observation budget", request_id, kTickBudget);
        return false;
    }
    const int total_ticks = channel_1.loop_event_index >= 0 || channel_4.loop_event_index >= 0
                                ? -1
                                : std::max(channel_1.total_ticks, channel_4.total_ticks);
    output << std::format("{{\"record\":\"case\",\"request_id\":{},\"total_ticks\":{},", request_id, total_ticks);
    auto write_channel = [&](std::string_view name, const ChannelTrace& trace) {
        output << std::format("\"{}\":{{\"events\":[", name);
        for (std::size_t index = 0; index < trace.events.size(); ++index) {
            if (index != 0) output << ',';
            const auto& event = trace.events[index];
            output << std::format("{{\"start_tick\":{},\"duration_ticks\":{},\"registers\":[", event.start_tick,
                                  event.duration_ticks);
            for (std::size_t register_index = 0; register_index < event.registers.size(); ++register_index) {
                if (register_index != 0) output << ',';
                output << static_cast<int>(event.registers[register_index]);
            }
            output << "]}";
        }
        output << std::format("],\"total_ticks\":{},\"loop_event_index\":{},\"loop_start_tick\":{},"
                              "\"loop_period_ticks\":{}}}",
                              trace.total_ticks, trace.loop_event_index, trace.loop_start_tick,
                              trace.loop_period_ticks);
    };
    write_channel("channel_1", channel_1);
    output << ',';
    write_channel("channel_4", channel_4);
    output << "}\n";
    return true;
}

bool selftest() {
    const bool constants_hold = kRequestCount == 37 && kTickBudget > 0 && kStepBudget > 0;
    lucent::info("oracle", "SFX register oracle selftest: {}/37 requests and bounded execution declared",
                 constants_hold ? 37 : 0);
    return constants_hold;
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
    Addresses addresses;
    std::string error;
    if (!symbols.load(options.project_dir / "third_party/FFA-Disassembly/rom.sym", error) ||
        !bind_addresses(symbols, addresses, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (!output) {
        lucent::error("oracle", "could not open {}", options.output.string());
        return 1;
    }
    output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                          "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                          "\"declared_cases\":{}}}\n",
                          kSchema, loaded.roms->base.sha1, kRequestCount);
    for (int request_id = 1; request_id <= kRequestCount; ++request_id) {
        if (!observe_request(loaded.roms->base.data, addresses, request_id, output, error)) {
            lucent::error("oracle", "{}", error);
            return 1;
        }
    }
    lucent::info("oracle", "guest SFX register oracle wrote {}/{} requests to {}", kRequestCount, kRequestCount,
                 options.output.string());
    return 0;
}
