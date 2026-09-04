#include <algorithm>
#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
#include <ostream>
#include <string>
#include <string_view>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

constexpr std::uint8_t kCrystalItem    = 0x32;
constexpr std::uint8_t kControlItem    = 0x33;
constexpr std::uint8_t kFirstBuffItem  = 0x34;
constexpr std::uint8_t kLastBuffItem   = 0x37;
constexpr std::uint8_t kFirstItemId    = 0x09;
constexpr std::uint8_t kRecordBytes    = 0x10;
constexpr std::uint8_t kTimerBytes     = 5;
constexpr std::uint8_t kTimerCount     = 16;
constexpr std::uint16_t kBaseBuffTicks = 0x258;
constexpr int kSavePayloadBytes        = 123;
constexpr std::uint64_t kStepBudget    = 200'000;
constexpr std::string_view kSchema     = "ffa.consumable-item-effect/v1";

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
    std::uint16_t timer_new     = 0;
    std::uint16_t timer_start   = 0;
    std::uint16_t timer_free    = 0;
    std::uint16_t clear_buff    = 0;
    std::uint16_t save_routine  = 0;
    std::uint16_t save_writer   = 0;
    std::uint16_t current_item  = 0;
    std::uint16_t hp_low        = 0;
    std::uint16_t hp_high       = 0;
    std::uint16_t will_charge   = 0;
    std::uint16_t will_subpoint = 0;
    std::uint16_t misc_flags    = 0;
    std::uint16_t stats         = 0;
    std::uint16_t buff_backup   = 0;
    std::uint16_t buff_timer    = 0;
    std::uint16_t timers        = 0;
    std::uint16_t save_header   = 0;
    std::uint16_t window_flags  = 0;
    std::uint16_t selected_menu = 0;
};

enum class EffectKind : std::uint8_t { kCrystal, kUnsupported, kStatBuff };

struct CaseSpec {
    std::string_view id;
    EffectKind kind;
    std::uint8_t item;
    std::uint8_t charge;
    std::uint8_t subpoint;
    std::array<std::uint8_t, 4> stats;
    int expected_entries;
};

constexpr std::array kCases{
    CaseSpec{"crystal_empty", EffectKind::kCrystal, kCrystalItem, 0, 0, {}, 21},
    CaseSpec{"crystal_partial", EffectKind::kCrystal, kCrystalItem, 7, 23, {}, 21},
    CaseSpec{"crystal_full_extreme_subpoint", EffectKind::kCrystal, kCrystalItem, 0x40, 0xFF, {}, 21},
    CaseSpec{"unsupported_control", EffectKind::kUnsupported, kControlItem, 7, 23, {}, 37},
    CaseSpec{"nectar_power", EffectKind::kStatBuff, 0x34, 0, 0, {2, 2, 2, 2}, 16},
    CaseSpec{"stamina_cap", EffectKind::kStatBuff, 0x35, 0x40, 0, {90, 2, 3, 4}, 17},
    CaseSpec{"wisdom", EffectKind::kStatBuff, 0x36, 7, 0, {5, 6, 7, 8}, 18},
    CaseSpec{"will_cap", EffectKind::kStatBuff, 0x37, 1, 0, {1, 2, 3, 90}, 19},
};

struct Trace {
    int list_entries_scanned = 0;
    int set_will_calls       = 0;
    int empty_draw_calls     = 0;
    int charge_draw_calls    = 0;
    int timer_new_calls      = 0;
    int timer_start_calls    = 0;
    int timer_free_calls     = 0;
    int save_bytes_written   = 0;
    std::array<std::uint8_t, 4> saved_stats{};
    bool saved_stats_captured = false;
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
        error = std::format("consumable item oracle requires {} in bank ${:02x}", name, expected_bank);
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
           require_symbol(symbols, "timerNew", 0, addresses.timer_new, error) &&
           require_symbol(symbols, "timerStart", 0, addresses.timer_start, error) &&
           require_symbol(symbols, "timerFree", 0, addresses.timer_free, error) &&
           require_symbol(symbols, "clearItemBuff", 0, addresses.clear_buff, error) &&
           require_symbol(symbols, "jp_02_71fb", 2, addresses.save_routine, error) &&
           require_symbol(symbols, "writeDEtimesBtoSRAM", 2, addresses.save_writer, error) &&
           require_symbol(symbols, "wCurrentItemOrSpellInUse", 0, addresses.current_item, error) &&
           require_symbol(symbols, "wHPLow", 0, addresses.hp_low, error) &&
           require_symbol(symbols, "wHPHigh", 0, addresses.hp_high, error) &&
           require_symbol(symbols, "wWillCharge", 0, addresses.will_charge, error) &&
           require_symbol(symbols, "wWillChargeSubPoint", 0, addresses.will_subpoint, error) &&
           require_symbol(symbols, "wMiscFlags", 0, addresses.misc_flags, error) &&
           require_symbol(symbols, "wStatStamina", 0, addresses.stats, error) &&
           require_symbol(symbols, "wStatStaminaBuffBackup", 0, addresses.buff_backup, error) &&
           require_symbol(symbols, "wNectarStaminaTimerNumber", 0, addresses.buff_timer, error) &&
           require_symbol(symbols, "wTimers", 0, addresses.timers, error) &&
           require_symbol(symbols, "wSRAMSaveHeader", 0, addresses.save_header, error) &&
           require_symbol(symbols, "wWindowFlags", 0, addresses.window_flags, error) &&
           require_symbol(symbols, "wSelectedMenuIndex", 0, addresses.selected_menu, error);
}

template <std::size_t Size> void write_bytes(std::ostream& output, const std::array<std::uint8_t, Size>& bytes) {
    output << '[';
    for (std::size_t index = 0; index < bytes.size(); ++index) {
        if (index != 0) output << ',';
        output << static_cast<int>(bytes[index]);
    }
    output << ']';
}

template <std::size_t Size>
std::array<std::uint8_t, Size> read_bytes(const ffa::gb::Machine& machine, std::uint16_t address) {
    std::array<std::uint8_t, Size> result{};
    for (std::size_t index = 0; index < result.size(); ++index)
        result[index] = machine.peek(static_cast<std::uint16_t>(address + index));
    return result;
}

template <std::size_t Size>
void write_bytes(std::ostream& output, const ffa::gb::Machine& machine, std::uint16_t address) {
    write_bytes(output, read_bytes<Size>(machine, address));
}

std::uint16_t item_record_address(const Addresses& addresses, std::uint8_t item) {
    return static_cast<std::uint16_t>(addresses.item_table +
                                      static_cast<std::uint16_t>(item - kFirstItemId) * kRecordBytes);
}

bool invoke(ffa::gb::Machine& machine, std::uint16_t routine, std::string& error) {
    auto input = machine.registers();
    input.sp   = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

void install_trace(ffa::gb::Machine& machine, const Addresses& addresses, Trace& trace) {
    machine.set_ret_stubs(std::array{addresses.draw_empty, addresses.draw_charge});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == addresses.item_lookup) ++trace.list_entries_scanned;
        if (pc == addresses.set_will_max) ++trace.set_will_calls;
        if (pc == addresses.draw_empty) ++trace.empty_draw_calls;
        if (pc == addresses.draw_charge) ++trace.charge_draw_calls;
        if (pc == addresses.timer_new) ++trace.timer_new_calls;
        if (pc == addresses.timer_start) ++trace.timer_start_calls;
        if (pc == addresses.timer_free) ++trace.timer_free_calls;
        if (pc == addresses.save_writer) {
            ++trace.save_bytes_written;
            const auto registers = machine.registers();
            if (!trace.saved_stats_captured && registers.de == addresses.save_header && registers.b() == 0x31) {
                trace.saved_stats          = read_bytes<4>(machine, addresses.stats);
                trace.saved_stats_captured = true;
            }
        }
        return false;
    });
}

void initialize_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case) {
    machine.poke(0x2100, 2);
    machine.poke(addresses.current_item, test_case.item);
    machine.poke(addresses.hp_low, 1);
    machine.poke(addresses.hp_high, 0);
    machine.poke(addresses.will_charge, test_case.charge);
    machine.poke(addresses.will_subpoint, test_case.subpoint);
    machine.poke(addresses.misc_flags, 0);
    machine.poke(addresses.buff_timer, 0xFF);
    machine.poke(addresses.window_flags, 0);
    machine.poke(addresses.selected_menu, 0);
    for (std::uint16_t offset = 0; offset < kTimerBytes * kTimerCount; ++offset)
        machine.poke(static_cast<std::uint16_t>(addresses.timers + offset), 0);
    for (std::size_t index = 0; index < test_case.stats.size(); ++index) {
        machine.poke(static_cast<std::uint16_t>(addresses.stats + index), test_case.stats[index]);
        machine.poke(static_cast<std::uint16_t>(addresses.buff_backup + index), 0xA5);
    }
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
}

bool observe_crystal_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case,
                          const Trace& trace, std::ostream& output, std::string& error) {
    const bool effect          = trace.set_will_calls == 1;
    const bool expected_effect = test_case.kind == EffectKind::kCrystal;
    if (effect != expected_effect || trace.list_entries_scanned != test_case.expected_entries ||
        trace.empty_draw_calls != (effect ? 1 : 0) || trace.charge_draw_calls != (effect ? 1 : 0) ||
        trace.timer_new_calls != 0 || trace.timer_start_calls != 0) {
        error =
            std::format("{} observed effect={} lookups={} timer-new={} timer-start={}; expected effect={} lookups={}",
                        test_case.id, effect, trace.list_entries_scanned, trace.timer_new_calls,
                        trace.timer_start_calls, expected_effect, test_case.expected_entries);
        return false;
    }

    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"effect_kind\":\"{}\","
                          "\"item_id\":{},\"initial_charge\":{},\"initial_subpoint\":{},"
                          "\"effect_ok\":{},\"will_filled\":{},\"final_charge\":{},"
                          "\"final_subpoint\":{},\"list_entries_scanned\":{},\"set_will_calls\":{},"
                          "\"empty_draw_calls\":{},\"charge_draw_calls\":{},\"item_record_bytes\":",
                          test_case.id, expected_effect ? "crystal" : "unsupported", test_case.item, test_case.charge,
                          test_case.subpoint, effect, effect, machine.peek(addresses.will_charge),
                          machine.peek(addresses.will_subpoint), trace.list_entries_scanned, trace.set_will_calls,
                          trace.empty_draw_calls, trace.charge_draw_calls);
    write_bytes<kRecordBytes>(output, machine, item_record_address(addresses, test_case.item));
    output << "}\n";
    return true;
}

std::array<std::uint8_t, 4> expected_buffed_stats(const CaseSpec& test_case,
                                                  const std::array<std::uint8_t, kRecordBytes>& record) {
    std::array<std::uint8_t, 4> result = test_case.stats;
    const std::array bonuses{
        static_cast<std::uint8_t>((record[0x0B] >> 4) & 0x0F), static_cast<std::uint8_t>(record[0x0B] & 0x0F),
        static_cast<std::uint8_t>((record[0x0C] >> 4) & 0x0F), static_cast<std::uint8_t>(record[0x0C] & 0x0F)};
    for (std::size_t index = 0; index < result.size(); ++index)
        result[index] = static_cast<std::uint8_t>(std::min<int>(result[index] + bonuses[index], 0x63));
    return result;
}

bool observe_buff_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case, Trace& trace,
                       std::ostream& output, std::string& error) {
    const auto record   = read_bytes<kRecordBytes>(machine, item_record_address(addresses, test_case.item));
    const auto expected = expected_buffed_stats(test_case, record);
    const auto boosted  = read_bytes<4>(machine, addresses.stats);
    const auto backup   = read_bytes<4>(machine, addresses.buff_backup);
    const auto timer_id = machine.peek(addresses.buff_timer);
    if (timer_id >= kTimerCount) {
        error = std::format("{} returned invalid timer ID {}", test_case.id, timer_id);
        return false;
    }
    const auto timer_address  = static_cast<std::uint16_t>(addresses.timers + timer_id * kTimerBytes);
    const auto timer          = read_bytes<kTimerBytes>(machine, timer_address);
    const auto expected_ticks = static_cast<std::uint16_t>(kBaseBuffTicks + test_case.charge * 10);
    const std::array<std::uint8_t, kTimerBytes> expected_timer{
        0x83, static_cast<std::uint8_t>(expected_ticks & 0xFF), static_cast<std::uint8_t>(expected_ticks >> 8),
        static_cast<std::uint8_t>(expected_ticks & 0xFF), static_cast<std::uint8_t>(expected_ticks >> 8)};
    if (trace.list_entries_scanned != test_case.expected_entries || trace.timer_new_calls != 1 ||
        trace.timer_start_calls != 1 || trace.set_will_calls != 0 || boosted != expected || backup != test_case.stats ||
        timer != expected_timer) {
        error = std::format("{} did not establish its decoded four-stat backup and timer transaction", test_case.id);
        return false;
    }

    if (!invoke(machine, addresses.save_routine, error)) return false;
    const auto saved_stats = trace.saved_stats;
    if (!trace.saved_stats_captured || trace.save_bytes_written != kSavePayloadBytes ||
        saved_stats != test_case.stats || read_bytes<4>(machine, addresses.stats) != boosted ||
        read_bytes<4>(machine, addresses.buff_backup) != backup ||
        read_bytes<kTimerBytes>(machine, timer_address) != timer || machine.peek(addresses.buff_timer) != timer_id) {
        const auto live_stats = read_bytes<4>(machine, addresses.stats);
        error                 = std::format(
            "{} save route observed saved [{},{},{},{}], live [{},{},{},{}], timer {}, writes {}, "
            "captured {}, backup-match {}, timer-match {}; expected saved [{},{},{},{}], live "
            "[{},{},{},{}], timer {}",
            test_case.id, saved_stats[0], saved_stats[1], saved_stats[2], saved_stats[3], live_stats[0], live_stats[1],
            live_stats[2], live_stats[3], machine.peek(addresses.buff_timer), trace.save_bytes_written,
            trace.saved_stats_captured, read_bytes<4>(machine, addresses.buff_backup) == backup,
            read_bytes<kTimerBytes>(machine, timer_address) == timer, test_case.stats[0], test_case.stats[1],
            test_case.stats[2], test_case.stats[3], boosted[0], boosted[1], boosted[2], boosted[3], timer_id);
        return false;
    }
    const int save_bytes_written = trace.save_bytes_written;

    const std::uint8_t replacement = test_case.item == kLastBuffItem ? kFirstBuffItem : test_case.item + 1;
    trace                          = {};
    machine.poke(addresses.current_item, replacement);
    if (!invoke(machine, addresses.routine, error)) return false;
    const bool replacement_unchanged =
        read_bytes<4>(machine, addresses.stats) == boosted && read_bytes<4>(machine, addresses.buff_backup) == backup &&
        read_bytes<kTimerBytes>(machine, timer_address) == timer && machine.peek(addresses.buff_timer) == timer_id;
    if (!replacement_unchanged || trace.timer_new_calls != 0 || trace.timer_start_calls != 0) {
        error = std::format("{} replaced an already-active buff transaction", test_case.id);
        return false;
    }

    trace = {};
    if (!invoke(machine, addresses.clear_buff, error)) return false;
    const auto cleared_stats = read_bytes<4>(machine, addresses.stats);
    const auto cleared_timer = read_bytes<kTimerBytes>(machine, timer_address);
    if (trace.timer_free_calls != 1 || cleared_stats != test_case.stats || machine.peek(addresses.buff_timer) != 0xFF ||
        cleared_timer[0] != 0) {
        error = std::format("{} did not restore and free its active buff transaction", test_case.id);
        return false;
    }

    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"effect_kind\":\"stat_buff\","
                          "\"item_id\":{},\"initial_charge\":{},\"initial_stats\":",
                          test_case.id, test_case.item, test_case.charge);
    write_bytes(output, test_case.stats);
    output << ",\"effect_ok\":true,\"buff_applied\":true,\"boosted_stats\":";
    write_bytes(output, boosted);
    output << ",\"remaining_ticks\":" << expected_ticks << ",\"timer_active\":true,\"saved_stats\":";
    write_bytes(output, saved_stats);
    output << ",\"replacement_item_id\":" << static_cast<int>(replacement)
           << ",\"replacement_buff_applied\":false,\"replacement_state_unchanged\":true,\"cleared_stats\":";
    write_bytes(output, cleared_stats);
    output << ",\"cleared_timer_active\":false,\"list_entries_scanned\":" << test_case.expected_entries
           << ",\"timer_new_calls\":1,\"timer_start_calls\":1,\"timer_free_calls\":" << trace.timer_free_calls
           << ",\"guest_save_bytes_written\":" << save_bytes_written << ",\"guest_backup_stats\":";
    write_bytes(output, backup);
    output << ",\"guest_timer_id\":" << static_cast<int>(timer_id) << ",\"guest_timer_bytes\":";
    write_bytes(output, timer);
    output << ",\"item_record_bytes\":";
    write_bytes(output, record);
    output << "}\n";
    return true;
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case,
                  std::ostream& output, std::string& error) {
    initialize_case(machine, addresses, test_case);
    Trace trace;
    install_trace(machine, addresses, trace);
    if (!invoke(machine, addresses.routine, error)) return false;
    if (test_case.kind != EffectKind::kStatBuff)
        return observe_crystal_case(machine, addresses, test_case, trace, output, error);
    return observe_buff_case(machine, addresses, test_case, trace, output, error);
}

bool selftest() {
    int crystals = 0;
    int controls = 0;
    int buffs    = 0;
    for (const CaseSpec& test_case : kCases) {
        crystals += test_case.kind == EffectKind::kCrystal ? 1 : 0;
        controls += test_case.kind == EffectKind::kUnsupported ? 1 : 0;
        buffs += test_case.kind == EffectKind::kStatBuff ? 1 : 0;
    }
    if (crystals != 3 || controls != 1 || buffs != 4) {
        lucent::error("oracle", "consumable item oracle lost a positive family or its negative control");
        return false;
    }
    lucent::info("oracle", "consumable item oracle selftest: 3 Crystal, 4 timed-buff, and 1 negative case declared");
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
        lucent::error("oracle", "{}", error.empty() ? "could not write consumable observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest consumable oracle wrote {}/{} effect cases to {}", kCases.size(), kCases.size(),
                 options.output.string());
    return 0;
}
