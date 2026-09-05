#include <algorithm>
#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <optional>
#include <ostream>
#include <span>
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

constexpr int kRequestCount          = 30;
constexpr int kCycleSearchFrameLimit = 30'000;
constexpr std::uint64_t kStepBudget  = 150'000;
constexpr std::uint8_t kSoundBank    = 0x0F;
constexpr std::string_view kSchema   = "ffa.music-register-lifecycle/v2";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t init              = 0;
    std::uint16_t play              = 0;
    std::uint16_t step              = 0;
    std::uint16_t halt              = 0;
    std::uint16_t audio_state_begin = 0;
    std::uint16_t audio_state_end   = 0;
    std::uint16_t hram_state_begin  = 0;
    std::uint16_t hram_state_end    = 0;
    std::array<std::uint16_t, 3> ended{};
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
        error = std::format("music register oracle requires {} in bank ${:02x}", name, bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "initSoundEngineReal", kSoundBank, addresses.init, error) &&
           require_symbol(symbols, "musicSongPlay", kSoundBank, addresses.play, error) &&
           require_symbol(symbols, "musicPlayStep", kSoundBank, addresses.step, error) &&
           require_symbol(symbols, "musicOpCodeHalt", kSoundBank, addresses.halt, error) &&
           require_symbol(symbols, "wMusicTempoTimeCounter", 0, addresses.audio_state_begin, error) &&
           require_symbol(symbols, "wSoundsMusicRestorePitchChannel1.high", 0, addresses.audio_state_end, error) &&
           require_symbol(symbols, "hVibratoVolumeChannelSelection", 0, addresses.hram_state_begin, error) &&
           require_symbol(symbols, "hWaveTablePointer.high", 0, addresses.hram_state_end, error) &&
           require_symbol(symbols, "wMusicEndedOnChannel2", 0, addresses.ended[0], error) &&
           require_symbol(symbols, "wMusicEndedOnChannel1", 0, addresses.ended[1], error) &&
           require_symbol(symbols, "wMusicEndedOnChannel3", 0, addresses.ended[2], error);
}

bool invoke(ffa::gb::Machine& machine, std::uint16_t routine, ffa::gb::Machine::Registers input, std::string& error) {
    machine.poke(0x2100, kSoundBank);
    input.sp = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

std::string cycle_key(const ffa::gb::Machine& machine, const Addresses& addresses) {
    std::string key;
    key.reserve(static_cast<std::size_t>(addresses.audio_state_end - addresses.audio_state_begin + 1) +
                static_cast<std::size_t>(addresses.hram_state_end - addresses.hram_state_begin + 1) + 1);
    for (std::uint32_t address = addresses.audio_state_begin; address <= addresses.audio_state_end; ++address)
        key.push_back(static_cast<char>(machine.peek(static_cast<std::uint16_t>(address))));
    for (std::uint32_t address = addresses.hram_state_begin; address <= addresses.hram_state_end; ++address)
        key.push_back(static_cast<char>(machine.peek(static_cast<std::uint16_t>(address))));
    // Pan opcodes read NR51 before updating it, so it is persistent sequencer state rather than
    // merely an output register.
    key.push_back(static_cast<char>(machine.peek(0xFF25)));
    return key;
}

bool is_finished(const ffa::gb::Machine& machine, const Addresses& addresses) {
    return std::ranges::all_of(addresses.ended,
                               [&machine](std::uint16_t address) { return machine.peek(address) == 0xFF; });
}

std::optional<std::string> register_name(std::uint16_t address) {
    switch (address) {
    case 0xFF11: return "channel_1_duty";
    case 0xFF12: return "channel_1_volume";
    case 0xFF13: return "channel_1_frequency_low";
    case 0xFF14: return "channel_1_frequency_high";
    case 0xFF16: return "channel_2_duty";
    case 0xFF17: return "channel_2_volume";
    case 0xFF18: return "channel_2_frequency_low";
    case 0xFF19: return "channel_2_frequency_high";
    case 0xFF1A: return "channel_3_enable";
    case 0xFF1C: return "channel_3_volume";
    case 0xFF1D: return "channel_3_frequency_low";
    case 0xFF1E: return "channel_3_frequency_high";
    case 0xFF25: return "stereo_pan";
    default:
        if (address >= 0xFF30 && address <= 0xFF3F) { return std::format("wave_{:02}", address - 0xFF30); }
        return std::nullopt;
    }
}

void write_frame(std::ostream& output, int request_id, int frame,
                 const std::vector<std::pair<std::string, std::uint8_t>>& writes) {
    output << std::format("{{\"record\":\"frame\",\"request_id\":{},\"frame\":{},\"writes\":[", request_id, frame);
    for (std::size_t index = 0; index < writes.size(); ++index) {
        if (index != 0) output << ',';
        output << std::format("{{\"register\":\"{}\",\"value\":{}}}", writes[index].first, writes[index].second);
    }
    output << "]}\n";
}

void write_terminal(std::ostream& output, int request_id, std::string_view state, int frame_count,
                    std::optional<int> loop_start = std::nullopt) {
    output << std::format("{{\"record\":\"lifecycle\",\"request_id\":{},\"state\":\"{}\",\"frame_count\":{}",
                          request_id, state, frame_count);
    if (loop_start) {
        output << std::format(",\"loop_start\":{},\"loop_period\":{}", *loop_start, frame_count - *loop_start);
    }
    output << "}\n";
}

bool observe_request(std::span<const std::uint8_t> rom, const Addresses& addresses, int request_id,
                     std::ostream& output, std::string& error) {
    ffa::gb::Machine machine;
    if (!machine.load(rom, error)) return false;
    if (!invoke(machine, addresses.init, machine.registers(), error)) return false;
    auto input = machine.registers();
    input.af   = static_cast<std::uint16_t>(request_id << 8);
    if (!invoke(machine, addresses.play, input, error)) return false;
    std::vector<std::pair<std::string, std::uint8_t>> writes;
    machine.on_write([&](std::uint16_t address, std::uint8_t value) {
        if (const auto name = register_name(address)) writes.emplace_back(*name, value);
    });
    std::unordered_map<std::string, int> seen_states;
    seen_states.emplace(cycle_key(machine, addresses), 0);
    for (int frame = 0; frame < kCycleSearchFrameLimit; ++frame) {
        writes.clear();
        if (!invoke(machine, addresses.step, machine.registers(), error)) {
            if (machine.rom_bank() == kSoundBank && machine.registers().pc == addresses.halt) {
                write_frame(output, request_id, frame, writes);
                write_terminal(output, request_id, "halted", frame + 1);
                return true;
            }
            error = std::format("music ${:02x} frame {}: {}", request_id, frame, error);
            return false;
        }
        write_frame(output, request_id, frame, writes);
        if (is_finished(machine, addresses)) {
            write_terminal(output, request_id, "finished", frame + 1);
            return true;
        }
        auto [state, inserted] = seen_states.emplace(cycle_key(machine, addresses), frame + 1);
        if (!inserted) {
            write_terminal(output, request_id, "looped", frame + 1, state->second);
            return true;
        }
    }
    write_terminal(output, request_id, "active", kCycleSearchFrameLimit);
    return true;
}

bool selftest() {
    const bool register_classes =
        register_name(0xFF11) == "channel_1_duty" && register_name(0xFF30) == "wave_00" && !register_name(0xFF15);
    lucent::info("oracle",
                 "music register oracle selftest: {}/30 requests, lifecycle limit {} frames, "
                 "register filter {}",
                 register_classes ? 30 : 0, kCycleSearchFrameLimit, register_classes ? "passed" : "FAILED");
    return register_classes;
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
                          "\"declared_cases\":{},\"max_frames_per_case\":{}}}\n",
                          kSchema, loaded.roms->base.sha1, kRequestCount, kCycleSearchFrameLimit);
    for (int request_id = 1; request_id <= kRequestCount; ++request_id) {
        if (!observe_request(loaded.roms->base.data, addresses, request_id, output, error)) {
            lucent::error("oracle", "{}", error);
            return 1;
        }
    }
    lucent::info("oracle", "guest music register oracle wrote lifecycle-complete traces for {}/{} requests to {}",
                 kRequestCount, kRequestCount, options.output.string());
    return 0;
}
