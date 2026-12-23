// The general guest leg: runs routines of the player's real ROM on scripted inputs and prints what the
// ROM left in memory and registers.
//
// The other oracles in this tree each drive one routine with cases compiled in. A comparator that uses
// this one writes a command file instead, so a newly ported routine gets its guest leg without a new
// producer. Every value printed is read out of the guest; nothing is recomputed here.
//
// Commands, one per line (# starts a comment). An address is hex, or a name from rom.sym:
//   poke ADDR BYTE...          write bytes through the guest memory map
//   call NAME [a=..] [bc=..] [de=..] [hl=..]   run a routine to its ret with its own ROM bank mapped
//   stub NAME...               make these routines return at once (replaces the previous list)
//   save / load                keep or return to one in-memory checkpoint
//   state PATH / frames N / hold BUTTON... / release     drive the whole game
//   dump LABEL ADDR LENGTH     print {"label":..,"bytes":[..]}
//   regs LABEL                 print the registers the last call returned
//   expect ADDR          count executions of ADDR since the last `counts`
//   counts LABEL               print and clear those counts
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <iostream>
#include <map>
#include <optional>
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

namespace fs = std::filesystem;
using ffa::gb::Machine;

constexpr std::uint64_t kStepBudget       = 2'000'000;
constexpr std::uint16_t kBankWindow       = 0x2100;
constexpr std::uint16_t kSwitchableStart  = 0x4000;
constexpr std::uint16_t kStack            = 0xDFF0;
constexpr std::uint16_t kInterruptEnable  = 0xFFFF;
constexpr std::uint16_t kInterruptRequest = 0xFF0F;
constexpr int kHexBase                    = 16;
constexpr int kByteBits                   = 8;

struct Location {
    std::uint8_t bank  = 0;
    std::uint16_t addr = 0;
};

class Session {
  public:
    Session(const ffa::gb::SymbolTable& symbols, std::ostream& output) : symbols_(symbols), output_(output) {
        machine_.on_execute([this](std::uint16_t pc, std::uint8_t) {
            if (const auto found = counts_.find(pc); found != counts_.end()) ++found->second;
            return false;
        });
    }

    bool load(std::span<const std::uint8_t> rom, std::string& error) {
        if (!machine_.load(rom, error)) return false;
        machine_.poke(kInterruptEnable, 0);
        return true;
    }

    bool run(const std::string& line, std::string& error) {
        std::istringstream words(line);
        std::string command;
        if (!(words >> command) || command.front() == '#') return true;
        if (command == "poke") return poke(words, error);
        if (command == "call") return call(words, error);
        if (command == "stub") return stub(words, error);
        if (command == "save") return machine_.capture_checkpoint(checkpoint_, error);
        if (command == "load") return machine_.restore_checkpoint(checkpoint_, error);
        if (command == "state") return state(words, error);
        if (command == "frames") return frames(words, error);
        if (command == "hold") return hold(words, error);
        if (command == "release") return release();
        if (command == "dump") return dump(words, error);
        if (command == "regs") return registers(words);
        if (command == "expect") return expect(words, error);
        if (command == "counts") return counts(words);
        error = std::format("unknown command '{}'", command);
        return false;
    }

  private:
    std::optional<Location> resolve(const std::string& word, std::string& error) const {
        if (const auto* symbol = symbols_.find(word)) return Location{symbol->bank, symbol->addr};
        const std::size_t plus = word.find('+');
        if (plus != std::string::npos) {
            auto base = resolve(word.substr(0, plus), error);
            if (!base) return std::nullopt;
            base->addr = static_cast<std::uint16_t>(base->addr + std::stoi(word.substr(plus + 1), nullptr, kHexBase));
            return base;
        }
        Location location;
        std::size_t used        = 0;
        const std::size_t colon = word.find(':');
        try {
            if (colon != std::string::npos)
                location.bank = static_cast<std::uint8_t>(std::stoi(word.substr(0, colon), nullptr, kHexBase));
            const std::string digits = colon == std::string::npos ? word : word.substr(colon + 1);
            location.addr            = static_cast<std::uint16_t>(std::stoi(digits, &used, kHexBase));
            if (used != digits.size()) throw std::invalid_argument(word);
        } catch (const std::exception&) {
            error = std::format("'{}' is neither a symbol nor a hex address", word);
            return std::nullopt;
        }
        return location;
    }

    std::optional<Location> next(std::istringstream& words, std::string& error) const {
        std::string word;
        if (!(words >> word)) {
            error = "missing address";
            return std::nullopt;
        }
        return resolve(word, error);
    }

    bool poke(std::istringstream& words, std::string& error) {
        const auto target = next(words, error);
        if (!target) return false;
        std::uint16_t address = target->addr;
        std::string byte;
        while (words >> byte) machine_.poke(address++, static_cast<std::uint8_t>(std::stoi(byte, nullptr, kHexBase)));
        return true;
    }

    bool call(std::istringstream& words, std::string& error) {
        const auto target = next(words, error);
        if (!target) return false;
        Machine::Registers input;
        input.sp = kStack;
        std::string word;
        while (words >> word) {
            const std::size_t equals = word.find('=');
            const std::string name   = word.substr(0, equals);
            const auto value = static_cast<std::uint16_t>(std::stoi(word.substr(equals + 1), nullptr, kHexBase));
            if (name == "a") input.af = static_cast<std::uint16_t>(value << kByteBits);
            else if (name == "bc") input.bc = value;
            else if (name == "de") input.de = value;
            else if (name == "hl") input.hl = value;
            else {
                error = std::format("unknown register '{}'", name);
                return false;
            }
        }
        if (target->addr >= kSwitchableStart) {
            machine_.poke(kBankWindow, target->bank);
            if (machine_.rom_bank() != target->bank) {
                error = std::format("ROM bank ${:02x} did not map", target->bank);
                return false;
            }
        }
        machine_.poke(kInterruptEnable, 0);
        machine_.poke(kInterruptRequest, 0);
        return machine_.invoke_guest(target->addr, input, kStepBudget, returned_, error);
    }

    bool stub(std::istringstream& words, std::string& error) {
        std::vector<std::uint16_t> addresses;
        std::string word;
        while (words >> word) {
            const auto target = resolve(word, error);
            if (!target) return false;
            addresses.push_back(target->addr);
        }
        machine_.set_ret_stubs(addresses);
        return true;
    }

    bool state(std::istringstream& words, std::string& error) {
        std::string path;
        words >> path;
        return machine_.load_state(path, error);
    }

    bool frames(std::istringstream& words, std::string& error) {
        int count = 0;
        if (!(words >> count) || count < 1) {
            error = "frames needs a positive count";
            return false;
        }
        for (int index = 0; index < count; ++index) machine_.run_frame();
        return true;
    }

    bool hold(std::istringstream& words, std::string& error) {
        static const std::map<std::string, ffa::gb::Button> kButtons{
            {"right", ffa::gb::Button::kRight},   {"left", ffa::gb::Button::kLeft},   {"up", ffa::gb::Button::kUp},
            {"down", ffa::gb::Button::kDown},     {"a", ffa::gb::Button::kA},         {"b", ffa::gb::Button::kB},
            {"select", ffa::gb::Button::kSelect}, {"start", ffa::gb::Button::kStart},
        };
        std::string word;
        while (words >> word) {
            const auto button = kButtons.find(word);
            if (button == kButtons.end()) {
                error = std::format("unknown button '{}'", word);
                return false;
            }
            machine_.set_button(button->second, true);
            held_.push_back(button->second);
        }
        return true;
    }

    bool release() {
        for (const auto button : held_) machine_.set_button(button, false);
        held_.clear();
        return true;
    }

    bool dump(std::istringstream& words, std::string& error) {
        std::string label;
        words >> label;
        const auto target = next(words, error);
        int length        = 0;
        if (!target || !(words >> length) || length < 1) {
            if (error.empty()) error = "dump needs a label, an address and a length";
            return false;
        }
        output_ << std::format("{{\"label\":\"{}\",\"bytes\":[", label);
        for (int index = 0; index < length; ++index)
            output_ << (index ? "," : "")
                    << static_cast<int>(machine_.peek(static_cast<std::uint16_t>(target->addr + index)));
        output_ << "]}\n";
        return true;
    }

    bool registers(std::istringstream& words) {
        std::string label;
        words >> label;
        output_ << std::format("{{\"label\":\"{}\",\"af\":{},\"bc\":{},\"de\":{},\"hl\":{}}}\n", label, returned_.af,
                               returned_.bc, returned_.de, returned_.hl);
        return true;
    }

    bool expect(std::istringstream& words, std::string& error) {
        const auto target = next(words, error);
        if (!target) return false;
        counts_[target->addr] = 0;
        return true;
    }

    bool counts(std::istringstream& words) {
        std::string label;
        words >> label;
        output_ << std::format("{{\"label\":\"{}\",\"counts\":{{", label);
        bool first = true;
        for (auto& [address, count] : counts_) {
            output_ << (first ? "" : ",") << std::format("\"{:04x}\":{}", address, count);
            first = false;
            count = 0;
        }
        output_ << "}}\n";
        return true;
    }

    Machine machine_;
    const ffa::gb::SymbolTable& symbols_;
    std::ostream& output_;
    Machine::GuestCheckpoint checkpoint_;
    Machine::Registers returned_;
    std::map<std::uint16_t, int> counts_;
    std::vector<ffa::gb::Button> held_;
};

} // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path commands;
    for (int index = 1; index + 1 < argc; index += 2) {
        const std::string_view name = argv[index];
        if (name == "--project-dir") project_dir = argv[index + 1];
        else if (name == "--rom") rom = argv[index + 1];
        else if (name == "--commands") commands = argv[index + 1];
        else {
            lucent::error("oracle", "unknown argument {}", name);
            return 2;
        }
    }
    if (commands.empty()) {
        lucent::error("oracle", "--commands FILE is required");
        return 2;
    }
    ffa::load_dotenv(project_dir / ".env");
    const auto loaded = ffa::load_roms(project_dir, rom);
    if (!loaded.ok) {
        lucent::error("oracle", "{}", loaded.error);
        return 1;
    }
    ffa::gb::SymbolTable symbols;
    std::string error;
    if (!symbols.load(project_dir / "third_party/FFA-Disassembly/rom.sym", error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    std::ifstream input(commands);
    Session session(symbols, std::cout);
    if (!input || !session.load(loaded.roms->base.data, error)) {
        lucent::error("oracle", "{}", error.empty() ? "cannot read the command file" : error);
        return 1;
    }
    std::string line;
    for (int number = 1; std::getline(input, line); ++number) {
        if (!session.run(line, error)) {
            lucent::error("oracle", "line {}: {}", number, error);
            return 1;
        }
    }
    return 0;
}
