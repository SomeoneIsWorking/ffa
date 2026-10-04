#include <array>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <ostream>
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

constexpr std::uint64_t kStepBudget = 200'000;
constexpr std::string_view kSchema  = "ffa.save-contract/v1";

// jp_02_71fb's save branch ends with `ld A, $c6 / call writeSRAMByte`. The literal is not a memory
// write, so it is the one observed byte whose source address lies outside every observed block.
constexpr std::uint8_t kSaveTerminator = 0xC6;
// getGraphicsAndMusicState and formatSaveHeader write the magic number $6c into the first payload
// byte; checkSaveGameIntegrity reads it back as the save identity.
constexpr std::uint8_t kSaveMagic = 0x6C;

constexpr int kPayloadBytes   = 123;
constexpr int kExpectedBlocks = 4;
// openSaveScreen clears wWindowFlags bit 2; jp_02_71fb branches to the load routine when it is set.
constexpr std::uint8_t kLoadScreenBit = 0x04;
// wNectarStaminaTimerNumber == $ff means no timed stat buff is active, so the save writes the live
// stats rather than swapping in the backup first.
constexpr std::uint8_t kInactiveBuffTimer = 0xFF;
constexpr std::uint16_t kStackTop         = 0xDFF0;
// The guest's ROM bank shadow. bank00 $201b `ld [$2100], A` is how the game asks SameBoy for a bank,
// and invoke_guest() maps no bank itself, so an invocation has to name the one it means.
constexpr std::uint16_t kRomBankRegister = 0x2100;
// jp_02_71fb and its callees all live in bank $02.
constexpr std::uint8_t kSaveBank = 2;

// The recorded transient exclusions of the save contract. Each base is resolved from rom.sym so a
// moved symbol is a build error rather than a silently compared constant.
constexpr std::array<std::pair<std::string_view, int>, 5> kExcludedTransients{{
    {"wRndState0", 2},
    {"wRndState1", 1},
    {"wNpcRuntimeData", 192},
    {"wWillCharge", 1},
    {"wWillChargeSubPoint", 1},
}};

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t save_routine        = 0;
    std::uint16_t block_writer        = 0;
    std::uint16_t byte_writer         = 0;
    std::uint16_t window_flags        = 0;
    std::uint16_t selected_menu       = 0;
    std::uint16_t nectar_timer        = 0;
    std::uint16_t save_header         = 0;
    std::uint16_t equipped_power      = 0;
    std::uint16_t item_amounts        = 0;
    std::uint16_t resume_record       = 0;
    std::uint16_t music               = 0;
    std::uint16_t boy_name            = 0;
    std::uint16_t girl_name           = 0;
    std::uint16_t hp_low              = 0;
    std::uint16_t level               = 0;
    std::uint16_t status_effect       = 0;
    std::uint16_t current_magic_power = 0;
    std::uint16_t bank_stack          = 0;
};

struct CaseSpec {
    std::string_view id;
    std::uint8_t fill;
    std::uint8_t nibble_fill;
};

constexpr std::array kCases{
    CaseSpec{"zeroed_progression", 0x00, 0x00},
    CaseSpec{"distinct_durable_bytes", 0x5A, 0x3C},
    CaseSpec{"saturated_vitals", 0xFF, 0x0F},
    CaseSpec{"loaded_inventory", 0xA5, 0x69},
};

// One observed writeSRAMByte call: where the byte came from, what it held, and how many bytes the
// enclosing writeDEtimesBtoSRAM loop had left.
struct WriteRecord {
    std::uint16_t source   = 0;
    std::uint8_t value     = 0;
    std::uint8_t remaining = 0;
};

struct ObservedBlock {
    std::uint16_t base = 0;
    int length         = 0;
};

struct Observation {
    std::vector<WriteRecord> payload;
    std::vector<ObservedBlock> blocks;
    std::vector<WriteRecord> literals;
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
    const auto* symbol = symbols.find(name);
    if (!symbol || symbol->bank != expected_bank) {
        error = std::format("save contract oracle requires {} in bank ${:02x}", name, expected_bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "jp_02_71fb", 2, addresses.save_routine, error) &&
           require_symbol(symbols, "writeDEtimesBtoSRAM", 2, addresses.block_writer, error) &&
           require_symbol(symbols, "writeSRAMByte", 2, addresses.byte_writer, error) &&
           require_symbol(symbols, "wWindowFlags", 0, addresses.window_flags, error) &&
           require_symbol(symbols, "wSelectedMenuIndex", 0, addresses.selected_menu, error) &&
           require_symbol(symbols, "wNectarStaminaTimerNumber", 0, addresses.nectar_timer, error) &&
           require_symbol(symbols, "wSRAMSaveHeader", 0, addresses.save_header, error) &&
           require_symbol(symbols, "wEquippedWeaponPower", 0, addresses.equipped_power, error) &&
           require_symbol(symbols, "wItemInventoryAmount", 0, addresses.item_amounts, error) &&
           require_symbol(symbols, "wDialogX", 0, addresses.resume_record, error) &&
           require_symbol(symbols, "wMusic", 0, addresses.music, error) &&
           require_symbol(symbols, "wBoyName", 0, addresses.boy_name, error) &&
           require_symbol(symbols, "wGirlName", 0, addresses.girl_name, error) &&
           require_symbol(symbols, "wHPLow", 0, addresses.hp_low, error) &&
           require_symbol(symbols, "wLevel", 0, addresses.level, error) &&
           require_symbol(symbols, "wStatusEffect", 0, addresses.status_effect, error) &&
           require_symbol(symbols, "wCurrentMagicPower", 0, addresses.current_magic_power, error) &&
           require_symbol(symbols, "wBankStack", 0, addresses.bank_stack, error);
}

bool bind_exclusions(const ffa::gb::SymbolTable& symbols, std::vector<std::uint16_t>& bases, std::string& error) {
    bases.clear();
    for (const auto& [name, length] : kExcludedTransients) {
        const auto* symbol = symbols.find(name);
        if (!symbol || symbol->bank != 0) {
            error = std::format("save contract oracle requires transient {} in bank $00", name);
            return false;
        }
        if (length < 1) {
            error = std::format("save contract oracle has a non-positive extent for {}", name);
            return false;
        }
        bases.push_back(symbol->addr);
    }
    return true;
}

// Always writes a labelled JSON field: an unlabelled string is not valid JSON, and a save trace
// that does not parse is a silently verified nothing.
void write_address_value(std::ostream& output, std::uint16_t address) {
    output << std::format("\"0x{:04x}\"", address);
}

// Only object members need a key; an array element is legitimately a bare string.
void write_address_field(std::ostream& output, std::string_view key, std::uint16_t address) {
    output << std::format("\"{}\":\"0x{:04x}\"", key, address);
}

void write_records(std::ostream& output, const std::vector<WriteRecord>& records) {
    output << '[';
    for (std::size_t index = 0; index < records.size(); ++index) {
        if (index != 0) output << ',';
        output << "{";
        write_address_field(output, "address", records[index].source);
        output << std::format(",\"value\":{}", static_cast<int>(records[index].value));
        output << "}";
    }
    output << ']';
}

// invoke_guest() sets PC and pushes a return sentinel; it maps no ROM bank. The save writer is bank
// $02 code, so the bank has to be selected before the first step or the routine body is never
// fetched. This is the same setup src/app/consumable_item_oracle_main.cpp uses to reach jp_02_71fb.
bool invoke(ffa::gb::Machine& machine, const Addresses& addresses, std::uint16_t routine, std::string& error) {
    machine.poke(addresses.bank_stack, kSaveBank);
    machine.poke(kRomBankRegister, kSaveBank);
    auto input = machine.registers();
    input.sp   = kStackTop;
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

// Splits the observed writeSRAMByte stream into the durable payload's blocks and its literals.
// writeDEtimesBtoSRAM calls writeSRAMByte B times with the base in DE, decrementing B once per byte,
// so within a block the remaining count strictly decreases and restarts higher on the next block.
Observation partition(std::vector<WriteRecord> writes) {
    Observation observation;
    int current                     = -1;
    std::uint8_t previous_remaining = 0;
    for (const WriteRecord& record : writes) {
        // A drained block leaves B == 0, so the $c6 literal is the one write that arrives with no
        // remaining count. It belongs to no block and is identified by that, not by its address.
        if (record.remaining == 0) {
            observation.literals.push_back(record);
            previous_remaining = record.remaining;
            continue;
        }
        const bool starts_block = current < 0 || record.remaining > previous_remaining;
        if (starts_block) {
            observation.blocks.push_back({record.source, 0});
            current = static_cast<int>(observation.blocks.size()) - 1;
        }
        ++observation.blocks[static_cast<std::size_t>(current)].length;
        observation.payload.push_back(record);
        previous_remaining = record.remaining;
    }
    return observation;
}

void prime_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case) {
    machine.poke(kRomBankRegister, kSaveBank);
    machine.poke(addresses.bank_stack, kSaveBank);
    machine.poke(addresses.window_flags, 0);
    machine.poke(addresses.selected_menu, 0);
    machine.poke(addresses.nectar_timer, kInactiveBuffTimer);
    // Give every durable byte a distinct value so a per-address value disagreement is identifiable.
    const std::array<std::pair<std::uint16_t, int>, 4> regions{{
        {addresses.save_header, 49},
        {addresses.equipped_power, 50},
        {addresses.item_amounts, 16},
        {addresses.resume_record, 8},
    }};
    std::uint8_t value = test_case.fill;
    for (const auto& [base, length] : regions) {
        for (int offset = 0; offset < length; ++offset) {
            machine.poke(static_cast<std::uint16_t>(base + offset), value);
            value = static_cast<std::uint8_t>(value + test_case.nibble_fill + 1);
        }
    }
    machine.poke(addresses.music, value);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case,
                  std::ostream& output, std::string& error) {
    prime_case(machine, addresses, test_case);
    std::vector<WriteRecord> writes;
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == addresses.byte_writer) {
            const auto registers = machine.registers();
            writes.push_back({registers.de, registers.a(), registers.b()});
        }
        return false;
    });
    if (!invoke(machine, addresses, addresses.save_routine, error)) return false;

    const Observation observation = partition(std::move(writes));
    const int payload             = static_cast<int>(observation.payload.size());
    const bool single_terminator =
        observation.literals.size() == 1 && observation.literals.front().value == kSaveTerminator;
    const bool magic_written = !observation.payload.empty() &&
                               observation.payload.front().source == addresses.save_header &&
                               observation.payload.front().value == kSaveMagic;
    if (payload != kPayloadBytes || observation.blocks.size() != kExpectedBlocks || !single_terminator ||
        !magic_written) {
        error = std::format("{} observed {} payload bytes in {} blocks and {} literals (terminator {}); expected "
                            "{} in {} blocks and one $c6 literal",
                            test_case.id, payload, observation.blocks.size(), observation.literals.size(),
                            observation.literals.empty() ? 0 : static_cast<int>(observation.literals.front().value),
                            kPayloadBytes, kExpectedBlocks);
        return false;
    }

    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"payload_bytes\":{},"
                          "\"block_count\":{},\"durable_addresses\":",
                          test_case.id, payload, observation.blocks.size());
    output << '[';
    for (std::size_t index = 0; index < observation.payload.size(); ++index) {
        if (index != 0) output << ',';
        write_address_value(output, observation.payload[index].source);
    }
    output << "],\"durable_values\":[";
    for (std::size_t index = 0; index < observation.payload.size(); ++index) {
        if (index != 0) output << ',';
        output << static_cast<int>(observation.payload[index].value);
    }
    output << "],\"blocks\":[";
    for (std::size_t index = 0; index < observation.blocks.size(); ++index) {
        if (index != 0) output << ',';
        output << "{";
        write_address_field(output, "base", observation.blocks[index].base);
        output << std::format(",\"length\":{},\"addresses\":[", observation.blocks[index].length);
        for (int offset = 0; offset < observation.blocks[index].length; ++offset) {
            if (offset != 0) output << ',';
            write_address_value(output, static_cast<std::uint16_t>(observation.blocks[index].base + offset));
        }
        output << "]}";
    }
    output << "],\"terminator\":{";
    write_address_field(output, "address", observation.literals.front().source);
    output << std::format(",\"value\":{}", static_cast<int>(observation.literals.front().value));
    output << "}}\n";
    return true;
}

bool selftest() {
    if (kCases.size() != 4 || kPayloadBytes != 123 || kExpectedBlocks != 4 || kExcludedTransients.size() != 5 ||
        kSaveTerminator != 0xC6 || kSaveMagic != 0x6C) {
        lucent::error("oracle", "save contract oracle lost its declared payload, block or exclusion count");
        return false;
    }
    // A synthetic writer trace shaped like jp_02_71fb's: four blocks of 49/50/16/8 bytes, each call
    // carrying the loop's remaining count, then one literal $c6 terminator outside every block.
    std::vector<WriteRecord> probe;
    const std::array<std::pair<std::uint16_t, int>, 4> blocks{{
        {0xD7A7, 49},
        {0xD6BF, 50},
        {0xD69B, 16},
        {0xD4A7, 8},
    }};
    for (const auto& [base, length] : blocks) {
        for (int offset = 0; offset < length; ++offset) {
            probe.push_back({static_cast<std::uint16_t>(base + offset), static_cast<std::uint8_t>(offset),
                             static_cast<std::uint8_t>(length - offset)});
        }
    }
    probe.push_back({0xD4AF, kSaveTerminator, 0});
    const Observation observed = partition(std::move(probe));
    int payload                = 0;
    for (const ObservedBlock& block : observed.blocks) payload += block.length;
    if (observed.blocks.size() != kExpectedBlocks || payload != kPayloadBytes || observed.literals.size() != 1 ||
        observed.literals.front().value != kSaveTerminator || observed.literals.front().source != 0xD4AF) {
        lucent::error("oracle",
                      "save contract oracle could not partition its own writer-trace fixture: "
                      "{} blocks, {} payload bytes, {} literals",
                      observed.blocks.size(), payload, observed.literals.size());
        return false;
    }
    lucent::info("oracle",
                 "save contract oracle selftest: 4 durable cases, {} payload bytes in {} blocks "
                 "and one $c6 literal partitioned from {} excluded transients",
                 kPayloadBytes, kExpectedBlocks, kExcludedTransients.size());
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
    std::vector<std::uint16_t> excluded_bases;
    if (!bind_exclusions(symbols, excluded_bases, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }

    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (output) {
        output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                              "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                              "\"declared_cases\":{},\"save_routine\":\"jp_02_71fb\","
                              "\"block_writer\":\"writeDEtimesBtoSRAM\",\"byte_writer\":\"writeSRAMByte\","
                              "\"payload_bytes\":{},\"block_count\":{},\"terminator_value\":{},"
                              "\"excluded_transients\":[",
                              kSchema, loaded.roms->base.sha1, kCases.size(), kPayloadBytes, kExpectedBlocks,
                              kSaveTerminator);
        for (std::size_t index = 0; index < kExcludedTransients.size(); ++index) {
            if (index != 0) output << ',';
            output << "{";
            output << std::format("\"symbol\":\"{}\",", kExcludedTransients[index].first);
            write_address_field(output, "address", excluded_bases[index]);
            output << std::format(",\"length\":{}}}", kExcludedTransients[index].second);
        }
        output << "]}\n";
    }
    bool observed = static_cast<bool>(output);
    for (const CaseSpec& test_case : kCases) {
        ffa::gb::Machine machine;
        observed = observed && machine.load(loaded.roms->base.data, error) &&
                   observe_case(machine, addresses, test_case, output, error);
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write save contract observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest save contract oracle wrote {}/{} cases of {} durable bytes to {}", kCases.size(),
                 kCases.size(), kPayloadBytes, options.output.string());
    return 0;
}
