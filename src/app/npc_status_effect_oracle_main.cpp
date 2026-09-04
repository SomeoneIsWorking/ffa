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

constexpr std::uint8_t kStatusMute      = 0x40;
constexpr std::uint8_t kStatusSleep     = 0x80;
constexpr std::uint8_t kElement         = 0x80;
constexpr std::uint8_t kInitialStatus   = 0x20;
constexpr std::uint8_t kInitialMana     = 5;
constexpr std::uint8_t kRecastCharge    = 2;
constexpr std::uint8_t kFirstObjectId   = 7;
constexpr std::uint8_t kTargetCount     = 8;
constexpr std::uint8_t kTimerBytes      = 5;
constexpr std::uint8_t kRecordBytes     = 0x10;
constexpr std::uint16_t kNpcRecordBytes = 0x18;
constexpr std::uint16_t kNpcStatsBytes  = 0x0E;
constexpr std::uint16_t kObjectBytes    = 0x10;
constexpr std::uint16_t kImmunityOffset = 0x04;
constexpr std::uint64_t kStepBudget     = 300'000;
constexpr std::string_view kSchema      = "ffa.npc-status-effect/v1";
constexpr std::array<std::uint8_t, 5> kActions{1, 2, 3, 4, 0xFF};

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t effect             = 0;
    std::uint16_t spell_table        = 0;
    std::uint16_t item_table         = 0;
    std::uint16_t item_lookup        = 0;
    std::uint16_t timer_new          = 0;
    std::uint16_t timer_start        = 0;
    std::uint16_t timer_free         = 0;
    std::uint16_t timer_tick         = 0;
    std::uint16_t inflict_sleep      = 0;
    std::uint16_t inflict_mute       = 0;
    std::uint16_t read_immunity      = 0;
    std::uint16_t action_gate        = 0;
    std::uint16_t draw_mana          = 0;
    std::uint16_t draw_empty_will    = 0;
    std::uint16_t draw_will          = 0;
    std::uint16_t current_effect     = 0;
    std::uint16_t hp                 = 0;
    std::uint16_t mana               = 0;
    std::uint16_t will_charge        = 0;
    std::uint16_t will_subpoint      = 0;
    std::uint16_t misc_flags         = 0;
    std::uint16_t equipped_elements  = 0;
    std::uint16_t sleep_timer        = 0;
    std::uint16_t mute_timer         = 0;
    std::uint16_t timers             = 0;
    std::uint16_t npc_runtime        = 0;
    std::uint16_t npc_stats_table    = 0;
    std::uint16_t object_runtime     = 0;
    std::uint16_t bank_stack         = 0;
    std::uint16_t bank_stack_pointer = 0;
};

enum class SourceKind : std::uint8_t { kSpell, kItem };

struct CaseSpec {
    std::string_view id;
    SourceKind source;
    std::uint8_t unified_id;
    std::uint8_t status_mask;
    std::uint8_t will_charge;
    int expected_lookups;
};

constexpr std::array kCases{
    CaseSpec{"mute_spell_empty_will", SourceKind::kSpell, 0x03, kStatusMute, 0, 26},
    CaseSpec{"mute_item_full_will", SourceKind::kItem, 0x13, kStatusMute, 0x40, 27},
    CaseSpec{"sleep_spell_partial_will", SourceKind::kSpell, 0x04, kStatusSleep, 7, 23},
    CaseSpec{"sleep_item_low_will", SourceKind::kItem, 0x14, kStatusSleep, 1, 24},
};

struct Trace {
    int item_lookups             = 0;
    int timer_new_calls          = 0;
    int timer_start_calls        = 0;
    int timer_free_calls         = 0;
    int status_inflict_calls     = 0;
    int vulnerable_slots_scanned = 0;
    int action_gate_calls        = 0;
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
        error = std::format("NPC status oracle requires {} in bank ${:02x}", name, bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& a, std::string& error) {
    return require_symbol(symbols, "doSpellOrItemEffect", 2, a.effect, error) &&
           require_symbol(symbols, "spellDataTable", 2, a.spell_table, error) &&
           require_symbol(symbols, "itemDataTable", 2, a.item_table, error) &&
           require_symbol(symbols, "getItemOffsetBandCifInList", 2, a.item_lookup, error) &&
           require_symbol(symbols, "timerNew", 0, a.timer_new, error) &&
           require_symbol(symbols, "timerStart", 0, a.timer_start, error) &&
           require_symbol(symbols, "timerFree", 0, a.timer_free, error) &&
           require_symbol(symbols, "timerCheckExpiredOrTickAllTimers", 0, a.timer_tick, error) &&
           require_symbol(symbols, "inflictVulnerableNpcsSlep", 3, a.inflict_sleep, error) &&
           require_symbol(symbols, "inflictVulnerableNpcsMute", 3, a.inflict_mute, error) &&
           require_symbol(symbols, "getNpcElementalImmunities", 3, a.read_immunity, error) &&
           require_symbol(symbols, "call_03_418b", 3, a.action_gate, error) &&
           require_symbol(symbols, "drawManaOnStatusBar", 2, a.draw_mana, error) &&
           require_symbol(symbols, "drawEmptyWillBar_trampoline", 0, a.draw_empty_will, error) &&
           require_symbol(symbols, "drawWillBarCharge_trampoline", 0, a.draw_will, error) &&
           require_symbol(symbols, "wCurrentItemOrSpellInUse", 0, a.current_effect, error) &&
           require_symbol(symbols, "wHPLow", 0, a.hp, error) && require_symbol(symbols, "wManaLow", 0, a.mana, error) &&
           require_symbol(symbols, "wWillCharge", 0, a.will_charge, error) &&
           require_symbol(symbols, "wWillChargeSubPoint", 0, a.will_subpoint, error) &&
           require_symbol(symbols, "wMiscFlags", 0, a.misc_flags, error) &&
           require_symbol(symbols, "wEquippedItemElements", 0, a.equipped_elements, error) &&
           require_symbol(symbols, "wSlepTimerNumber", 0, a.sleep_timer, error) &&
           require_symbol(symbols, "wMuteTimerNumber", 0, a.mute_timer, error) &&
           require_symbol(symbols, "wTimers", 0, a.timers, error) &&
           require_symbol(symbols, "wNpcRuntimeData", 0, a.npc_runtime, error) &&
           require_symbol(symbols, "npcStatsTable", 3, a.npc_stats_table, error) &&
           require_symbol(symbols, "wObjectRuntimeData", 0, a.object_runtime, error) &&
           require_symbol(symbols, "wBankStack", 0, a.bank_stack, error) &&
           require_symbol(symbols, "hBankStackPointer", 0, a.bank_stack_pointer, error);
}

template <std::size_t Size>
std::array<std::uint8_t, Size> read_bytes(const ffa::gb::Machine& machine, std::uint16_t address) {
    std::array<std::uint8_t, Size> result{};
    for (std::size_t index = 0; index < Size; ++index)
        result[index] = machine.peek(static_cast<std::uint16_t>(address + index));
    return result;
}

template <typename Range> void write_values(std::ostream& output, const Range& values) {
    output << '[';
    std::size_t index = 0;
    for (const auto value : values) {
        if (index++ != 0) output << ',';
        output << static_cast<unsigned>(value);
    }
    output << ']';
}

template <std::size_t Size> void write_bools(std::ostream& output, const std::array<bool, Size>& values) {
    output << '[';
    for (std::size_t index = 0; index < values.size(); ++index) {
        if (index != 0) output << ',';
        output << (values[index] ? "true" : "false");
    }
    output << ']';
}

std::uint16_t record_address(const Addresses& a, const CaseSpec& test_case) {
    const auto index = test_case.source == SourceKind::kSpell ? test_case.unified_id - 1 : test_case.unified_id - 9;
    const auto base  = test_case.source == SourceKind::kSpell ? a.spell_table : a.item_table;
    return static_cast<std::uint16_t>(base + index * kRecordBytes);
}

std::uint16_t target_address(const Addresses& a, std::uint8_t slot) {
    return static_cast<std::uint16_t>(a.npc_runtime + slot * kNpcRecordBytes);
}

std::uint16_t timer_address(const Addresses& a, std::uint8_t timer_id) {
    return static_cast<std::uint16_t>(a.timers + timer_id * kTimerBytes);
}

bool invoke(ffa::gb::Machine& machine, const Addresses& a, std::uint16_t routine, std::uint8_t bank,
            ffa::gb::Machine::Registers input, ffa::gb::Machine::Registers& returned, std::string& error) {
    machine.poke(a.bank_stack_pointer, static_cast<std::uint8_t>(a.bank_stack));
    machine.poke(a.bank_stack, bank);
    machine.poke(0x2100, bank);
    input.sp = 0xDFF0;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

bool invoke_plain(ffa::gb::Machine& machine, const Addresses& a, std::uint16_t routine, std::uint8_t bank,
                  std::string& error) {
    ffa::gb::Machine::Registers returned;
    return invoke(machine, a, routine, bank, machine.registers(), returned, error);
}

void install_trace(ffa::gb::Machine& machine, const Addresses& a, Trace& trace) {
    machine.set_ret_stubs(std::array{a.draw_mana, a.draw_empty_will, a.draw_will});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        const auto bank = machine.rom_bank();
        if (bank == 2 && pc == a.item_lookup) ++trace.item_lookups;
        if (pc == a.timer_new) ++trace.timer_new_calls;
        if (pc == a.timer_start) ++trace.timer_start_calls;
        if (pc == a.timer_free) ++trace.timer_free_calls;
        if (bank == 3 && (pc == a.inflict_sleep || pc == a.inflict_mute)) ++trace.status_inflict_calls;
        if (bank == 3 && pc == a.read_immunity) ++trace.vulnerable_slots_scanned;
        if (bank == 3 && pc == a.action_gate) ++trace.action_gate_calls;
        return false;
    });
}

void initialize_case(ffa::gb::Machine& machine, const Addresses& a, const CaseSpec& test_case) {
    machine.poke(a.current_effect, test_case.unified_id);
    machine.poke(a.hp, 1);
    machine.poke(static_cast<std::uint16_t>(a.hp + 1), 0);
    machine.poke(a.mana, kInitialMana);
    machine.poke(static_cast<std::uint16_t>(a.mana + 1), 0);
    machine.poke(a.will_charge, test_case.will_charge);
    machine.poke(a.will_subpoint, 23);
    machine.poke(a.misc_flags, 0);
    machine.poke(a.equipped_elements, kElement);
    machine.poke(a.sleep_timer, 0);
    machine.poke(a.mute_timer, 0);
    for (std::uint16_t offset = 0; offset < 16 * kTimerBytes; ++offset)
        machine.poke(static_cast<std::uint16_t>(a.timers + offset), 0);
    machine.poke(a.timers, 0x83); // Occupy timer zero: zero is also the status owner's inactive sentinel.
    machine.poke(static_cast<std::uint16_t>(a.timers + 1), 0xFF);
    machine.poke(static_cast<std::uint16_t>(a.timers + 3), 0xFF);

    for (std::uint8_t slot = 0; slot < kTargetCount; ++slot) {
        const auto target    = target_address(a, slot);
        const auto object_id = static_cast<std::uint8_t>(kFirstObjectId + slot);
        const auto stats     = static_cast<std::uint16_t>(a.npc_stats_table + (slot % 2) * kNpcStatsBytes);
        for (std::uint16_t offset = 0; offset < kNpcRecordBytes; ++offset)
            machine.poke(static_cast<std::uint16_t>(target + offset), 0);
        machine.poke(target, object_id);
        machine.poke(static_cast<std::uint16_t>(target + 0x0A), kInitialStatus);
        machine.poke(static_cast<std::uint16_t>(target + 0x10), static_cast<std::uint8_t>(stats));
        machine.poke(static_cast<std::uint16_t>(target + 0x11), static_cast<std::uint8_t>(stats >> 8));
        const auto object = static_cast<std::uint16_t>(a.object_runtime + object_id * kObjectBytes);
        machine.poke(object, object_id);
        machine.poke(static_cast<std::uint16_t>(object + 2), 0x10);
    }
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
}

std::array<std::uint8_t, kTargetCount> target_statuses(const ffa::gb::Machine& machine, const Addresses& a) {
    std::array<std::uint8_t, kTargetCount> statuses{};
    for (std::uint8_t slot = 0; slot < kTargetCount; ++slot)
        statuses[slot] = machine.peek(static_cast<std::uint16_t>(target_address(a, slot) + 0x0A));
    return statuses;
}

std::array<std::uint8_t, kTargetCount> source_immunities(ffa::gb::Machine& machine, const Addresses& a) {
    machine.poke(0x2100, 3);
    std::array<std::uint8_t, kTargetCount> immunities{};
    for (std::uint8_t slot = 0; slot < kTargetCount; ++slot) {
        const auto stats = static_cast<std::uint16_t>(a.npc_stats_table + (slot % 2) * kNpcStatsBytes);
        immunities[slot] = machine.peek(static_cast<std::uint16_t>(stats + kImmunityOffset));
    }
    return immunities;
}

bool action_suppressed(ffa::gb::Machine& machine, const Addresses& a, std::uint8_t slot, std::uint8_t action,
                       bool& suppressed, std::string& error) {
    auto input = machine.registers();
    input.af   = static_cast<std::uint16_t>(action) << 8;
    input.de   = target_address(a, slot);
    ffa::gb::Machine::Registers returned;
    if (!invoke(machine, a, a.action_gate, 3, input, returned, error)) return false;
    suppressed = (returned.f() & 0x80) != 0;
    return true;
}

bool observe_actions(ffa::gb::Machine& machine, const Addresses& a, std::uint8_t slot,
                     std::array<bool, kActions.size()>& result, std::string& error) {
    for (std::size_t index = 0; index < kActions.size(); ++index)
        if (!action_suppressed(machine, a, slot, kActions[index], result[index], error)) return false;
    return true;
}

bool validate_statuses(const std::array<std::uint8_t, kTargetCount>& statuses, std::uint8_t mask) {
    for (std::size_t slot = 0; slot < statuses.size(); ++slot) {
        const auto expected = static_cast<std::uint8_t>(kInitialStatus | (slot % 2 == 0 ? mask : 0));
        if (statuses[slot] != expected) return false;
    }
    return true;
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& a, const CaseSpec& test_case, std::ostream& output,
                  std::string& error) {
    initialize_case(machine, a, test_case);
    const auto immunities = source_immunities(machine, a);
    const std::array<std::uint8_t, kTargetCount> expected_immunities{0x10, 0xFF, 0x10, 0xFF, 0x10, 0xFF, 0x10, 0xFF};
    if (immunities != expected_immunities) {
        error = std::format("{} source immunity rows no longer provide the required positive/negative matrix",
                            test_case.id);
        return false;
    }
    Trace trace;
    install_trace(machine, a, trace);
    if (!invoke_plain(machine, a, a.effect, 2, error)) return false;

    const auto status_timer = test_case.status_mask == kStatusMute ? a.mute_timer : a.sleep_timer;
    const auto other_timer  = test_case.status_mask == kStatusMute ? a.sleep_timer : a.mute_timer;
    const auto timer_id     = machine.peek(status_timer);
    const auto duration     = static_cast<std::uint16_t>(kElement + 16 * test_case.will_charge);
    const std::array<std::uint8_t, kTimerBytes> expected_timer{
        0x83, static_cast<std::uint8_t>(duration), static_cast<std::uint8_t>(duration >> 8),
        static_cast<std::uint8_t>(duration), static_cast<std::uint8_t>(duration >> 8)};
    const auto first_statuses = target_statuses(machine, a);
    const auto mana_cost      = test_case.source == SourceKind::kSpell ? 1 : 0;
    if (timer_id != 1 || machine.peek(other_timer) != 0 ||
        read_bytes<kTimerBytes>(machine, timer_address(a, timer_id)) != expected_timer ||
        !validate_statuses(first_statuses, test_case.status_mask) || machine.peek(a.will_charge) != 0 ||
        machine.peek(a.will_subpoint) != 23 || machine.peek(a.mana) != kInitialMana - mana_cost ||
        trace.item_lookups != test_case.expected_lookups || trace.timer_new_calls != 1 ||
        trace.timer_start_calls != 1 || trace.timer_free_calls != 0 || trace.status_inflict_calls != 1 ||
        trace.vulnerable_slots_scanned != 8) {
        const auto actual_timer = read_bytes<kTimerBytes>(machine, timer_address(a, timer_id));
        error                   = std::format(
            "{} first transaction: timer={} other={} bytes=[{},{},{},{},{}] statuses=[{},{},{},{},{},{},{},{}] "
            "will={}/{} mana={} lookups={} new/start/free={}/{}/{} inflicts={} slots={}",
            test_case.id, timer_id, machine.peek(other_timer), actual_timer[0], actual_timer[1], actual_timer[2],
            actual_timer[3], actual_timer[4], first_statuses[0], first_statuses[1], first_statuses[2],
            first_statuses[3], first_statuses[4], first_statuses[5], first_statuses[6], first_statuses[7],
            machine.peek(a.will_charge), machine.peek(a.will_subpoint), machine.peek(a.mana), trace.item_lookups,
            trace.timer_new_calls, trace.timer_start_calls, trace.timer_free_calls, trace.status_inflict_calls,
            trace.vulnerable_slots_scanned);
        return false;
    }

    machine.poke(a.will_charge, kRecastCharge);
    if (!invoke_plain(machine, a, a.effect, 2, error)) return false;
    const auto recast_duration = static_cast<std::uint16_t>(kElement + 16 * kRecastCharge);
    const std::array<std::uint8_t, kTimerBytes> expected_recast_timer{
        0x83, static_cast<std::uint8_t>(recast_duration), static_cast<std::uint8_t>(recast_duration >> 8),
        static_cast<std::uint8_t>(recast_duration), static_cast<std::uint8_t>(recast_duration >> 8)};
    const auto recast_statuses = target_statuses(machine, a);
    if (machine.peek(status_timer) != timer_id ||
        read_bytes<kTimerBytes>(machine, timer_address(a, timer_id)) != expected_recast_timer ||
        recast_statuses != first_statuses || trace.timer_new_calls != 2 || trace.timer_start_calls != 2 ||
        trace.timer_free_calls != 1 || trace.status_inflict_calls != 2 || trace.vulnerable_slots_scanned != 16 ||
        machine.peek(a.mana) != kInitialMana - 2 * mana_cost || machine.peek(a.will_charge) != 0) {
        error = std::format("{} did not replace its active timer through the guest recast route", test_case.id);
        return false;
    }

    std::array<bool, kActions.size()> vulnerable_actions{};
    std::array<bool, kActions.size()> immune_actions{};
    if (!observe_actions(machine, a, 0, vulnerable_actions, error) ||
        !observe_actions(machine, a, 1, immune_actions, error))
        return false;
    const std::array<bool, kActions.size()> expected_vulnerable = test_case.status_mask == kStatusMute
                                                                      ? std::array{false, true, false, false, false}
                                                                      : std::array{false, false, false, true, true};
    if (vulnerable_actions != expected_vulnerable || immune_actions != std::array<bool, 5>{}) {
        error = std::format("{} returned the wrong live selected-action suppression matrix", test_case.id);
        return false;
    }

    const auto active_timer_address = timer_address(a, timer_id);
    machine.poke(static_cast<std::uint16_t>(active_timer_address + 1), 1);
    machine.poke(static_cast<std::uint16_t>(active_timer_address + 2), 0);
    auto tick_input = machine.registers();
    tick_input.af   = 0xFF00;
    ffa::gb::Machine::Registers tick_returned;
    if (!invoke(machine, a, a.timer_tick, 0, tick_input, tick_returned, error)) return false;
    bool expired_action_suppressed = true;
    if (!action_suppressed(machine, a, 0, test_case.status_mask == kStatusMute ? 2 : 4, expired_action_suppressed,
                           error))
        return false;
    const auto expired_statuses = target_statuses(machine, a);
    if (expired_action_suppressed || machine.peek(status_timer) != 0 || expired_statuses != recast_statuses ||
        trace.timer_free_calls != 2 || trace.action_gate_calls != 11) {
        error = std::format("{} did not disable the gate while retaining stored target bits on expiry", test_case.id);
        return false;
    }

    machine.poke(0x2100, 2);
    const auto record = read_bytes<kRecordBytes>(machine, record_address(a, test_case));
    output << std::format("{{\"record\":\"case\",\"case_id\":\"{}\",\"source_kind\":\"{}\","
                          "\"effect_kind\":\"{}\",\"unified_id\":{},\"status_mask\":{},"
                          "\"element_mask\":{},\"initial_will\":{},\"initial_subpoint\":23,"
                          "\"initial_mana\":{},\"mana_cost\":{},\"duration\":{},\"affected\":4,"
                          "\"final_will\":0,\"final_subpoint\":23,\"final_mana\":{},\"target_immunities\":",
                          test_case.id, test_case.source == SourceKind::kSpell ? "spell" : "item",
                          test_case.status_mask == kStatusMute ? "mute" : "sleep", test_case.unified_id,
                          test_case.status_mask, kElement, test_case.will_charge, kInitialMana, mana_cost, duration,
                          kInitialMana - 2 * mana_cost);
    write_values(output, immunities);
    output << ",\"target_statuses\":";
    write_values(output, first_statuses);
    output << ",\"actions\":";
    write_values(output, kActions);
    output << ",\"vulnerable_suppressed\":";
    write_bools(output, vulnerable_actions);
    output << ",\"immune_suppressed\":";
    write_bools(output, immune_actions);
    output << std::format(",\"recast_will\":{},\"recast_duration\":{},\"recast_target_statuses\":", kRecastCharge,
                          recast_duration);
    write_values(output, recast_statuses);
    output << ",\"expired_timer_active\":false,\"expired_action_suppressed\":false,\"expired_target_statuses\":";
    write_values(output, expired_statuses);
    output << std::format(",\"item_lookups\":{},\"guest_timer_id\":{},\"guest_timer_new_calls\":{},"
                          "\"guest_timer_start_calls\":{},\"guest_timer_free_calls\":{},"
                          "\"guest_status_inflict_calls\":{},\"guest_vulnerability_slots_scanned\":{},"
                          "\"guest_action_gate_calls\":{},"
                          "\"source_record_bytes\":",
                          trace.item_lookups, timer_id, trace.timer_new_calls, trace.timer_start_calls,
                          trace.timer_free_calls, trace.status_inflict_calls, trace.vulnerable_slots_scanned,
                          trace.action_gate_calls);
    write_values(output, record);
    output << "}\n";
    return true;
}

bool selftest() {
    int spells = 0;
    int items  = 0;
    int mute   = 0;
    int sleep  = 0;
    for (const auto& test_case : kCases) {
        spells += test_case.source == SourceKind::kSpell ? 1 : 0;
        items += test_case.source == SourceKind::kItem ? 1 : 0;
        mute += test_case.status_mask == kStatusMute ? 1 : 0;
        sleep += test_case.status_mask == kStatusSleep ? 1 : 0;
    }
    if (spells != 2 || items != 2 || mute != 2 || sleep != 2) {
        lucent::error("oracle", "NPC status oracle lost one of its four source/effect families");
        return false;
    }
    lucent::info("oracle", "NPC status oracle selftest: 2 spells and 2 items across Mute and Sleep declared");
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
    for (const auto& test_case : kCases) {
        ffa::gb::Machine machine;
        observed = observed && machine.load(loaded.roms->base.data, error) &&
                   observe_case(machine, addresses, test_case, output, error);
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write NPC status observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest NPC status oracle wrote {}/{} effect cases to {}", kCases.size(), kCases.size(),
                 options.output.string());
    return 0;
}
