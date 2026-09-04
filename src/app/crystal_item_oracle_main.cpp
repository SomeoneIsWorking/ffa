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

constexpr std::uint8_t kCrystalItem = 0x32;
constexpr std::uint8_t kControlItem = 0x33;
constexpr std::uint8_t kFirstItemId = 0x09;
constexpr std::uint8_t kRecordBytes = 0x10;
constexpr std::uint64_t kStepBudget = 200'000;
constexpr std::string_view kSchema  = "ffa.crystal-item-effect/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t routine       = 0;
    std::uint16_t item_table    = 0;
    std::uint16_t item_lookup   = 0;
    std::uint16_t set_will_max  = 0;
    std::uint16_t draw_empty    = 0;
    std::uint16_t draw_charge   = 0;
    std::uint16_t current_item  = 0;
    std::uint16_t hp_low        = 0;
    std::uint16_t hp_high       = 0;
    std::uint16_t will_charge   = 0;
    std::uint16_t will_subpoint = 0;
    std::uint16_t misc_flags    = 0;
};

struct CaseSpec {
    std::string_view id;
    std::uint8_t item;
    std::uint8_t charge;
    std::uint8_t subpoint;
    bool expects_effect;
    int expected_entries;
};

constexpr std::array kCases{
    CaseSpec{"empty", kCrystalItem, 0, 0, true, 21},
    CaseSpec{"partial", kCrystalItem, 7, 23, true, 21},
    CaseSpec{"full_extreme_subpoint", kCrystalItem, 0x40, 0xFF, true, 21},
    CaseSpec{"non_crystal_control", kControlItem, 7, 23, false, 37},
};

struct Trace {
    int list_entries_scanned = 0;
    int set_will_calls       = 0;
    int empty_draw_calls     = 0;
    int charge_draw_calls    = 0;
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
        error = std::format("crystal item oracle requires {} in bank ${:02x}", name, expected_bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "doSpellOrItemEffect", 2, addresses.routine, error) &&
           require_symbol(symbols, "itemDataTable", 2, addresses.item_table, error) &&
           require_symbol(symbols, "getItemOffsetBandCifInList", 2, addresses.item_lookup, error) &&
           require_symbol(symbols, "setWillBarMax", 0, addresses.set_will_max, error) &&
           require_symbol(symbols, "drawEmptyWillBar_trampoline", 0, addresses.draw_empty, error) &&
           require_symbol(symbols, "drawWillBarCharge_trampoline", 0, addresses.draw_charge, error) &&
           require_symbol(symbols, "wCurrentItemOrSpellInUse", 0, addresses.current_item, error) &&
           require_symbol(symbols, "wHPLow", 0, addresses.hp_low, error) &&
           require_symbol(symbols, "wHPHigh", 0, addresses.hp_high, error) &&
           require_symbol(symbols, "wWillCharge", 0, addresses.will_charge, error) &&
           require_symbol(symbols, "wWillChargeSubPoint", 0, addresses.will_subpoint, error) &&
           require_symbol(symbols, "wMiscFlags", 0, addresses.misc_flags, error);
}

void write_record_bytes(std::ostream& output, const ffa::gb::Machine& machine, std::uint16_t address) {
    output << '[';
    for (std::uint16_t offset = 0; offset < kRecordBytes; ++offset) {
        if (offset != 0) output << ',';
        output << static_cast<int>(machine.peek(static_cast<std::uint16_t>(address + offset)));
    }
    output << ']';
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case,
                  std::ostream& output, std::string& error) {
    machine.poke(0x2100, 2);
    machine.poke(addresses.current_item, test_case.item);
    machine.poke(addresses.hp_low, 1);
    machine.poke(addresses.hp_high, 0);
    machine.poke(addresses.will_charge, test_case.charge);
    machine.poke(addresses.will_subpoint, test_case.subpoint);
    machine.poke(addresses.misc_flags, 0);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);

    Trace trace;
    machine.set_ret_stubs(std::array{addresses.draw_empty, addresses.draw_charge});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == addresses.item_lookup) ++trace.list_entries_scanned;
        if (pc == addresses.set_will_max) ++trace.set_will_calls;
        if (pc == addresses.draw_empty) ++trace.empty_draw_calls;
        if (pc == addresses.draw_charge) ++trace.charge_draw_calls;
        return false;
    });

    auto input = machine.registers();
    input.sp   = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    if (!machine.invoke_guest(addresses.routine, input, kStepBudget, returned, error)) return false;

    const bool effect = trace.set_will_calls == 1;
    if (effect != test_case.expects_effect || trace.list_entries_scanned != test_case.expected_entries ||
        trace.empty_draw_calls != (effect ? 1 : 0) || trace.charge_draw_calls != (effect ? 1 : 0)) {
        error = std::format(
            "{} observed effect={} lookups={} empty-draws={} charge-draws={}; expected effect={} lookups={}",
            test_case.id, effect, trace.list_entries_scanned, trace.empty_draw_calls, trace.charge_draw_calls,
            test_case.expects_effect, test_case.expected_entries);
        return false;
    }

    const auto record = static_cast<std::uint16_t>(
        addresses.item_table + static_cast<std::uint16_t>(test_case.item - kFirstItemId) * kRecordBytes);
    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"item_id\":{},"
                          "\"initial_charge\":{},\"initial_subpoint\":{},\"effect_ok\":{},"
                          "\"will_filled\":{},\"final_charge\":{},\"final_subpoint\":{},"
                          "\"list_entries_scanned\":{},\"set_will_calls\":{},\"empty_draw_calls\":{},"
                          "\"charge_draw_calls\":{},\"item_record_bytes\":",
                          test_case.id, test_case.item, test_case.charge, test_case.subpoint, effect, effect,
                          machine.peek(addresses.will_charge), machine.peek(addresses.will_subpoint),
                          trace.list_entries_scanned, trace.set_will_calls, trace.empty_draw_calls,
                          trace.charge_draw_calls);
    write_record_bytes(output, machine, record);
    output << "}\n";
    return true;
}

bool selftest() {
    const bool valid = kCases.size() == 4 && kCases.front().item == kCrystalItem &&
                       kCases.back().item == kControlItem && !kCases.back().expects_effect;
    if (!valid) {
        lucent::error("oracle", "crystal item oracle case matrix lost its negative control");
        return false;
    }
    lucent::info("oracle", "crystal item oracle selftest: 3 positive cases and 1 negative control declared");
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

    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (output)
        output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                              "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                              "\"declared_cases\":{}}}\n",
                              kSchema, loaded.roms->base.sha1, kCases.size());
    bool observed = static_cast<bool>(output);
    for (const CaseSpec& test_case : kCases) {
        ffa::gb::Machine machine;
        observed = observed && machine.load(loaded.roms->base.data, error) &&
                   observe_case(machine, addresses, test_case, output, error);
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write Crystal observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest Crystal oracle wrote {}/{} effect cases to {}", kCases.size(), kCases.size(),
                 options.output.string());
    return 0;
}
