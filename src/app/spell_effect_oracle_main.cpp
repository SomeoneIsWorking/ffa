// Guest side of the FFA spell-effect differential.
//
// Bank 02's `doSpellOrItemEffect` is one routine for every consumable: it spends the decoded mana
// cost for spell IDs below $09, then walks the Cure / Heal-Status / Buff / Crystal / Sleep / Mute /
// Lights / Damage item lists and applies that family's effect. This producer drives the routine in
// the player's real ROM and reports what the ROM wrote, so the LÖVE spell owner can be compared
// against the guest instead of against a second guess at the arithmetic.
//
// Every number printed here is read out of the guest: registers captured at symbol-keyed addresses
// (`divMod`, `useWillCharge`, `doSpellOrItemEffect.jr_02_7015`, the four status-end routines) and
// WRAM after the routine returned. Nothing is recomputed here.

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

constexpr std::uint8_t kRecordBytes  = 0x10;
constexpr std::uint16_t kSpellIdCure = 0x01;
constexpr std::uint16_t kSpellIdHeal = 0x02;
constexpr std::uint16_t kGuestBank   = 2;
constexpr std::uint8_t kHpHighShift  = 8;
constexpr std::uint64_t kStepBudget  = 400'000;
constexpr std::string_view kSchema   = "ffa.spell-effect/v1";
// Written to the cartridge's bank window by every bank-02 oracle in this tree; `select_guest_bank`
// then proves the window really moved instead of trusting the poke.
constexpr std::uint16_t kBankWindow = 0x2100;
// Sentinel for "the HP-add site was never reached", so a case with no heal cannot be mistaken for
// a heal of $ffff.
constexpr int kNoObservation = -1;

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t routine          = 0;
    std::uint16_t spell_table      = 0;
    std::uint16_t init_timers      = 0;
    std::uint16_t start_status     = 0;
    std::uint16_t menu_function    = 0;
    std::uint16_t div_mod          = 0;
    std::uint16_t use_will_charge  = 0;
    std::uint16_t heal_addend      = 0;
    std::uint16_t mana_gate        = 0;
    std::uint16_t random_byte      = 0;
    std::uint16_t draw_hp          = 0;
    std::uint16_t draw_mana        = 0;
    std::uint16_t draw_will_empty  = 0;
    std::uint16_t draw_will_charge = 0;
    std::uint16_t end_poison       = 0;
    std::uint16_t end_dark         = 0;
    std::uint16_t end_stone        = 0;
    std::uint16_t end_moogle       = 0;
    std::uint16_t current_item     = 0;
    std::uint16_t hp_low           = 0;
    std::uint16_t hp_high          = 0;
    std::uint16_t max_hp_low       = 0;
    std::uint16_t max_hp_high      = 0;
    std::uint16_t mana_low         = 0;
    std::uint16_t max_mana_low     = 0;
    std::uint16_t wisdom           = 0;
    std::uint16_t will_charge      = 0;
    std::uint16_t will_subpoint    = 0;
    std::uint16_t status_effect    = 0;
    std::uint16_t misc_flags       = 0;
    std::uint16_t rnd_state0       = 0;
    std::uint16_t rnd_state1       = 0;
};

// The C register bank01's `.do_attack` holds when it casts the equipped spell: the attack-frame
// function table offset for the facing. It is a declared case input because the guest's Cure
// arithmetic adds a register pair after its Wisdom multiply, so leaving it unstated would let a
// caller-dependent term hide inside the heal.
struct CaseSpec {
    std::string_view id;
    std::uint16_t spell_id;
    std::uint16_t hp;
    std::uint16_t max_hp;
    std::uint16_t mana;
    std::uint16_t max_mana;
    std::uint8_t wisdom;
    std::uint8_t will_charge;
    std::uint8_t will_subpoint;
    std::uint8_t rnd_state0;
    std::uint8_t rnd_state1;
    std::uint8_t status_flags;
    std::uint8_t cast_register_c;
};

constexpr std::array kCases{
    // Cure $01. The Will charge selects the factor, the decoded element field is the divisor the
    // guest divides the random byte by, and Wisdom scales the product. HP starts well below the
    // maximum so the addend is visible instead of clamped away.
    CaseSpec{"cure_wisdom_three_no_charge", kSpellIdCure, 30, 120, 6, 9, 3, 0x00, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_wisdom_three_charge_16", kSpellIdCure, 30, 120, 6, 9, 3, 0x10, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_wisdom_three_charge_32", kSpellIdCure, 30, 120, 6, 9, 3, 0x20, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_wisdom_three_charge_48", kSpellIdCure, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_wisdom_three_charge_full", kSpellIdCure, 30, 120, 6, 9, 3, 0x40, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_wisdom_nine_charge_48", kSpellIdCure, 30, 120, 6, 9, 9, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_wisdom_forty_charge_48", kSpellIdCure, 30, 120, 6, 9, 40, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_seed_low_random_byte", kSpellIdCure, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x01, 0x00, 0x0E},
    CaseSpec{"cure_seed_high_random_byte", kSpellIdCure, 30, 120, 6, 9, 3, 0x30, 0x11, 0xFE, 0x40, 0x00, 0x0E},
    CaseSpec{"cure_cast_register_south", kSpellIdCure, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x00, 0x10},
    CaseSpec{"cure_clamped_at_max_hp", kSpellIdCure, 120, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_insufficient_mana", kSpellIdCure, 30, 120, 1, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"cure_defeated_player", kSpellIdCure, 0, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    // Heal $02. It clears Pois, Dark, Ston and Moogle through the shifted $0f selector, leaves Fuji
    // and the Will charge alone, and the guest's register tail compares the spell ID against $02.
    CaseSpec{"heal_all_statuses", kSpellIdHeal, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x1F, 0x0E},
    CaseSpec{"heal_poison_and_moogle", kSpellIdHeal, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x09, 0x0E},
    CaseSpec{"heal_fuji_only", kSpellIdHeal, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x10, 0x0E},
    CaseSpec{"heal_no_statuses", kSpellIdHeal, 30, 120, 6, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x00, 0x0E},
    CaseSpec{"heal_insufficient_mana", kSpellIdHeal, 30, 120, 0, 9, 3, 0x30, 0x11, 0x00, 0x05, 0x1F, 0x0E},
};

struct Trace {
    int random_calls          = 0;
    int mana_gate_calls       = 0;
    int will_calls            = 0;
    int heal_addend_hits      = 0;
    int cleared_poison        = 0;
    int cleared_dark          = 0;
    int cleared_stone         = 0;
    int cleared_moogle        = 0;
    int hp_draws              = 0;
    int mana_draws            = 0;
    bool divided              = false;
    std::uint16_t dividend    = 0;
    std::uint8_t divisor      = 0;
    std::uint8_t addend_high  = 0;
    std::uint8_t addend_low   = 0;
    std::uint16_t heal_addend = 0;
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
    const ffa::gb::Symbol* symbol = symbols.find(name);
    if (!symbol || symbol->bank != bank) {
        error = std::format("spell effect oracle requires {} in bank ${:02x}", name, bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& addresses, std::string& error) {
    return require_symbol(symbols, "doSpellOrItemEffect", 2, addresses.routine, error) &&
           require_symbol(symbols, "spellDataTable", 2, addresses.spell_table, error) &&
           require_symbol(symbols, "initTimers", 2, addresses.init_timers, error) &&
           require_symbol(symbols, "startStatusEffects", 2, addresses.start_status, error) &&
           require_symbol(symbols, "wMenuStateCurrentFunction", 0, addresses.menu_function, error) &&
           require_symbol(symbols, "useWillCharge", 0, addresses.use_will_charge, error) &&
           require_symbol(symbols, "doSpellOrItemEffect.jr_02_7015", 2, addresses.heal_addend, error) &&
           require_symbol(symbols, "castSpellIfSufficientMana", 2, addresses.mana_gate, error) &&
           require_symbol(symbols, "getRandomByte", 0, addresses.random_byte, error) &&
           require_symbol(symbols, "divMod", 0, addresses.div_mod, error) &&
           require_symbol(symbols, "drawHPOnStatuBar", 2, addresses.draw_hp, error) &&
           require_symbol(symbols, "drawManaOnStatusBar", 2, addresses.draw_mana, error) &&
           require_symbol(symbols, "drawEmptyWillBar_trampoline", 0, addresses.draw_will_empty, error) &&
           require_symbol(symbols, "drawWillBarCharge_trampoline", 0, addresses.draw_will_charge, error) &&
           require_symbol(symbols, "endPoisStatusEffect", 2, addresses.end_poison, error) &&
           require_symbol(symbols, "endDarkStatusEffect", 2, addresses.end_dark, error) &&
           require_symbol(symbols, "endStonStatusEffect", 2, addresses.end_stone, error) &&
           require_symbol(symbols, "endMoogStatusEffect", 2, addresses.end_moogle, error) &&
           require_symbol(symbols, "wCurrentItemOrSpellInUse", 0, addresses.current_item, error) &&
           require_symbol(symbols, "wHPLow", 0, addresses.hp_low, error) &&
           require_symbol(symbols, "wHPHigh", 0, addresses.hp_high, error) &&
           require_symbol(symbols, "wMaxHPLow", 0, addresses.max_hp_low, error) &&
           require_symbol(symbols, "wMaxHPHigh", 0, addresses.max_hp_high, error) &&
           require_symbol(symbols, "wManaLow", 0, addresses.mana_low, error) &&
           require_symbol(symbols, "wMaxManaLow", 0, addresses.max_mana_low, error) &&
           require_symbol(symbols, "wStatWisdom", 0, addresses.wisdom, error) &&
           require_symbol(symbols, "wWillCharge", 0, addresses.will_charge, error) &&
           require_symbol(symbols, "wWillChargeSubPoint", 0, addresses.will_subpoint, error) &&
           require_symbol(symbols, "wStatusEffect", 0, addresses.status_effect, error) &&
           require_symbol(symbols, "wMiscFlags", 0, addresses.misc_flags, error) &&
           require_symbol(symbols, "wRndState0", 0, addresses.rnd_state0, error) &&
           require_symbol(symbols, "wRndState1", 0, addresses.rnd_state1, error);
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

std::uint16_t spell_record_address(const Addresses& addresses, std::uint16_t spell_id) {
    return static_cast<std::uint16_t>(addresses.spell_table + (spell_id - 1) * kRecordBytes);
}

std::uint16_t read_vitals(const ffa::gb::Machine& machine, std::uint16_t low, std::uint16_t high) {
    return static_cast<std::uint16_t>(machine.peek(low) |
                                      (static_cast<std::uint16_t>(machine.peek(high)) << kHpHighShift));
}

// The cartridge maps its switchable bank through a write into the $2000 window, so a fresh machine
// starts on bank 1. Every bank-02 address this oracle invokes has to be reached through the bank-02
// window, and a probe proves the window moved rather than assuming the write landed.
bool select_guest_bank(ffa::gb::Machine& machine, std::string& error) {
    machine.poke(kBankWindow, kGuestBank);
    if (machine.rom_bank() != kGuestBank) {
        error = std::format("guest ROM bank stayed at ${:02x}; bank-02 routines would not run", machine.rom_bank());
        return false;
    }
    error.clear();
    return true;
}

bool invoke(ffa::gb::Machine& machine, std::uint16_t routine, ffa::gb::Machine::Registers input,
            ffa::gb::Machine::Registers& returned, std::string& error) {
    input.sp = 0xDFF0;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

void install_trace(ffa::gb::Machine& machine, const Addresses& addresses, Trace& trace) {
    machine.set_ret_stubs(
        std::array{addresses.draw_hp, addresses.draw_mana, addresses.draw_will_empty, addresses.draw_will_charge});
    machine.on_execute([&](std::uint16_t pc, std::uint8_t) {
        const auto registers = machine.registers();
        if (pc == addresses.div_mod) {
            trace.divided  = true;
            trace.dividend = registers.hl;
            trace.divisor  = registers.a();
        } else if (pc == addresses.random_byte) {
            ++trace.random_calls;
        } else if (pc == addresses.mana_gate) {
            ++trace.mana_gate_calls;
        } else if (pc == addresses.use_will_charge) {
            ++trace.will_calls;
        } else if (pc == addresses.heal_addend) {
            ++trace.heal_addend_hits;
            trace.heal_addend = registers.hl;
            trace.addend_high = registers.b();
            trace.addend_low  = registers.c();
        } else if (pc == addresses.end_poison) {
            ++trace.cleared_poison;
        } else if (pc == addresses.end_dark) {
            ++trace.cleared_dark;
        } else if (pc == addresses.end_stone) {
            ++trace.cleared_stone;
        } else if (pc == addresses.end_moogle) {
            ++trace.cleared_moogle;
        } else if (pc == addresses.draw_hp) {
            ++trace.hp_draws;
        } else if (pc == addresses.draw_mana) {
            ++trace.mana_draws;
        }
        return false;
    });
}

// The guest allocates its own status-effect timers through `initTimers`; without that the four
// `end*StatusEffect` routines would address timer records that were never allocated.
bool initialize_status_timers(ffa::gb::Machine& machine, const Addresses& addresses, std::string& error) {
    ffa::gb::Machine::Registers input;
    input.hl = 0x01E0;
    ffa::gb::Machine::Registers returned;
    return invoke(machine, addresses.init_timers, input, returned, error);
}

bool install_statuses(ffa::gb::Machine& machine, const Addresses& addresses, std::uint8_t flags, std::string& error) {
    ffa::gb::Machine::Registers input;
    input.bc = flags;
    ffa::gb::Machine::Registers returned;
    return invoke(machine, addresses.start_status, input, returned, error);
}

void initialize_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case) {
    machine.poke(addresses.current_item, static_cast<std::uint8_t>(test_case.spell_id));
    machine.poke(addresses.hp_low, static_cast<std::uint8_t>(test_case.hp & 0xFF));
    machine.poke(addresses.hp_high, static_cast<std::uint8_t>(test_case.hp >> kHpHighShift));
    machine.poke(addresses.max_hp_low, static_cast<std::uint8_t>(test_case.max_hp & 0xFF));
    machine.poke(addresses.max_hp_high, static_cast<std::uint8_t>(test_case.max_hp >> kHpHighShift));
    machine.poke(addresses.mana_low, static_cast<std::uint8_t>(test_case.mana));
    machine.poke(addresses.max_mana_low, static_cast<std::uint8_t>(test_case.max_mana));
    machine.poke(addresses.wisdom, test_case.wisdom);
    machine.poke(addresses.will_charge, test_case.will_charge);
    machine.poke(addresses.will_subpoint, test_case.will_subpoint);
    machine.poke(addresses.rnd_state0, test_case.rnd_state0);
    machine.poke(addresses.rnd_state1, test_case.rnd_state1);
    machine.poke(addresses.status_effect, test_case.status_flags);
    machine.poke(addresses.misc_flags, 0);
    // `startStatusEffects` finishes through `setMenuStateCurrentFunction`, whose zero-function
    // branch runs the menu-close window teardown; that path hops to bank 01 through a
    // `jp_to_bank` trampoline and never returns to the routine's own code page. The closed-window
    // flag takes the routine's early return instead, which is what the load path's own caller
    // state looks like when no window is open.
    machine.poke(addresses.menu_function, 0x80);
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
}

bool observe_case(ffa::gb::Machine& machine, const Addresses& addresses, const CaseSpec& test_case,
                  std::ostream& output, std::string& error) {
    initialize_case(machine, addresses, test_case);
    if (!initialize_status_timers(machine, addresses, error)) return false;
    if (test_case.status_flags != 0 && !install_statuses(machine, addresses, test_case.status_flags, error))
        return false;
    if (machine.peek(addresses.status_effect) != test_case.status_flags) {
        error = std::format("{} could not install status flags ${:02x}; guest has ${:02x}", test_case.id,
                            test_case.status_flags, machine.peek(addresses.status_effect));
        return false;
    }

    Trace trace;
    install_trace(machine, addresses, trace);
    ffa::gb::Machine::Registers input;
    input.bc = test_case.cast_register_c;
    ffa::gb::Machine::Registers returned;
    if (!invoke(machine, addresses.routine, input, returned, error)) return false;

    const std::uint16_t final_hp    = read_vitals(machine, addresses.hp_low, addresses.hp_high);
    const std::uint16_t final_mana  = machine.peek(addresses.mana_low);
    const std::uint8_t final_will   = machine.peek(addresses.will_charge);
    const std::uint8_t final_status = machine.peek(addresses.status_effect);
    if (final_hp > test_case.max_hp || final_mana > test_case.max_mana) {
        error = std::format("{} left HP {} or mana {} beyond its declared maximum", test_case.id, final_hp, final_mana);
        return false;
    }
    if (trace.heal_addend_hits > 1 || (trace.divided && trace.heal_addend_hits == 0)) {
        error = std::format("{} reached the HP-add site {} times after {} division(s)", test_case.id,
                            trace.heal_addend_hits, trace.divided ? 1 : 0);
        return false;
    }
    if (trace.cleared_poison > 1 || trace.cleared_dark > 1 || trace.cleared_stone > 1 || trace.cleared_moogle > 1) {
        error = std::format("{} cleared a status effect more than once", test_case.id);
        return false;
    }

    output << std::format(
        "{{\"record\":\"case\",\"case_id\":\"{}\",\"spell_id\":{},\"cast_register_c\":{},"
        "\"initial_hp\":{},\"max_hp\":{},\"initial_mana\":{},\"max_mana\":{},\"wisdom\":{},"
        "\"initial_will_charge\":{},\"initial_will_subpoint\":{},\"initial_status_flags\":{},"
        "\"initial_rng_state0\":{},\"initial_rng_state1\":{},\"final_hp\":{},\"final_mana\":{},"
        "\"final_will_charge\":{},\"final_will_subpoint\":{},\"final_status_flags\":{},"
        "\"final_rng_state0\":{},\"final_rng_state1\":{},\"mana_gate_calls\":{},\"random_calls\":{},"
        "\"will_calls\":{},\"divided\":{},\"divisor\":{},\"dividend\":{},\"addend_high_byte\":{},"
        "\"addend_low_byte\":{},\"heal_addend\":{},\"cleared_poison\":{},\"cleared_dark\":{},"
        "\"cleared_stone\":{},\"cleared_moogle\":{},\"hp_draws\":{},\"mana_draws\":{},"
        "\"effect_applied\":{},\"spell_record_bytes\":",
        test_case.id, test_case.spell_id, test_case.cast_register_c, test_case.hp, test_case.max_hp, test_case.mana,
        test_case.max_mana, test_case.wisdom, test_case.will_charge, test_case.will_subpoint, test_case.status_flags,
        test_case.rnd_state0, test_case.rnd_state1, final_hp, final_mana, final_will,
        machine.peek(addresses.will_subpoint), final_status, machine.peek(addresses.rnd_state0),
        machine.peek(addresses.rnd_state1), trace.mana_gate_calls, trace.random_calls, trace.will_calls, trace.divided,
        static_cast<int>(trace.divisor), trace.dividend, static_cast<int>(trace.addend_high),
        static_cast<int>(trace.addend_low), trace.heal_addend_hits == 1 ? trace.heal_addend : kNoObservation,
        trace.cleared_poison, trace.cleared_dark, trace.cleared_stone, trace.cleared_moogle, trace.hp_draws,
        trace.mana_draws,
        // The routine reports an effect by reaching the HP-add site or by clearing a status flag;
        // a route that spends nothing and reaches neither is a refusal, whatever its gate said.
        trace.heal_addend_hits == 1 ||
            trace.cleared_poison + trace.cleared_dark + trace.cleared_stone + trace.cleared_moogle > 0);
    write_bytes<kRecordBytes>(output, machine, spell_record_address(addresses, test_case.spell_id));
    output << "}\n";
    return true;
}

bool selftest() {
    int cure     = 0;
    int heal     = 0;
    int negative = 0;
    for (const CaseSpec& test_case : kCases) {
        if (test_case.spell_id == kSpellIdCure) ++cure;
        else if (test_case.spell_id == kSpellIdHeal) ++heal;
        if (test_case.hp == 0 || test_case.mana < 2) ++negative;
    }
    if (cure != 13 || heal != 5 || negative != 3) {
        lucent::error("oracle", "spell effect oracle lost a positive family or its negative controls");
        return false;
    }
    lucent::info("oracle", "spell effect oracle selftest: {} Cure, {} Heal and {} negative cases declared", cure, heal,
                 negative);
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
        const bool loaded_here = machine.load(loaded.roms->base.data, error) && select_guest_bank(machine, error);
        observed               = observed && loaded_here && observe_case(machine, addresses, test_case, output, error);
    }
    if (!observed) {
        lucent::error("oracle", "{}", error.empty() ? "could not write spell observations" : error);
        return 1;
    }
    lucent::info("oracle", "guest spell oracle wrote {}/{} effect cases to {}", kCases.size(), kCases.size(),
                 options.output.string());
    return 0;
}