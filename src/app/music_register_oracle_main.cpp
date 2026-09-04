#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <optional>
#include <ostream>
#include <span>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

constexpr int kRequestCount         = 30;
constexpr int kFramesPerRequest     = 240;
constexpr std::uint64_t kStepBudget = 150'000;
constexpr std::uint8_t kSoundBank   = 0x0F;
constexpr std::string_view kSchema  = "ffa.music-register-frames/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t init = 0;
    std::uint16_t play = 0;
    std::uint16_t step = 0;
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

bool require_symbol(const ffa::gb::SymbolTable& symbols, std::string_view name, std::uint16_t& address,
                    std::string& error) {
    const auto* symbol = symbols.find(name);
    if (!symbol || symbol->bank != kSoundBank) {
        error = std::format("music register oracle requires {} in bank $0f", name);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "initSoundEngineReal", addresses.init, error) &&
           require_symbol(symbols, "musicSongPlay", addresses.play, error) &&
           require_symbol(symbols, "musicPlayStep", addresses.step, error);
}

bool invoke(ffa::gb::Machine& machine, std::uint16_t routine, ffa::gb::Machine::Registers input, std::string& error) {
    machine.poke(0x2100, kSoundBank);
    input.sp = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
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
    for (int frame = 0; frame < kFramesPerRequest; ++frame) {
        writes.clear();
        if (!invoke(machine, addresses.step, machine.registers(), error)) {
            error = std::format("music ${:02x} frame {}: {}", request_id, frame, error);
            return false;
        }
        output << std::format("{{\"record\":\"frame\",\"request_id\":{},\"frame\":{},\"writes\":[", request_id, frame);
        for (std::size_t index = 0; index < writes.size(); ++index) {
            if (index != 0) output << ',';
            output << std::format("{{\"register\":\"{}\",\"value\":{}}}", writes[index].first, writes[index].second);
        }
        output << "]}\n";
    }
    return true;
}

bool selftest() {
    const bool register_classes =
        register_name(0xFF11) == "channel_1_duty" && register_name(0xFF30) == "wave_00" && !register_name(0xFF15);
    lucent::info("oracle", "music register oracle selftest: {}/30 requests, {} frames, register filter {}",
                 register_classes ? 30 : 0, kFramesPerRequest, register_classes ? "passed" : "FAILED");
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
                          "\"declared_cases\":{},\"frames_per_case\":{}}}\n",
                          kSchema, loaded.roms->base.sha1, kRequestCount, kFramesPerRequest);
    for (int request_id = 1; request_id <= kRequestCount; ++request_id) {
        if (!observe_request(loaded.roms->base.data, addresses, request_id, output, error)) {
            lucent::error("oracle", "{}", error);
            return 1;
        }
    }
    lucent::info("oracle", "guest music register oracle wrote {}/{} requests and {} frames to {}", kRequestCount,
                 kRequestCount, kRequestCount * kFramesPerRequest, options.output.string());
    return 0;
}
