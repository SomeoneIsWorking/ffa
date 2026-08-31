#include <array>
#include <cstdint>
#include <filesystem>
#include <format>
#include <fstream>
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

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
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
        } else {
            lucent::error("oracle", "unknown argument {}", argument);
            return false;
        }
    }
    return true;
}

class GuestStateReader {
  public:
    GuestStateReader(const ffa::gb::Machine& machine, const ffa::gb::SymbolTable& symbols)
        : machine_(machine), symbols_(symbols) {}

    bool byte(std::string_view name, std::uint8_t& result, std::string& error) const {
        const auto* symbol = symbols_.find(name);
        if (!symbol || !symbol->is_wram()) {
            error = std::format("required WRAM symbol {} is missing", name);
            return false;
        }
        result = machine_.peek(symbol->addr);
        return true;
    }

    bool bytes(std::string_view name, std::size_t count, std::vector<std::uint8_t>& result, std::string& error) const {
        const auto* symbol = symbols_.find(name);
        if (!symbol || !symbol->is_wram()) {
            error = std::format("required WRAM symbol {} is missing", name);
            return false;
        }
        if (static_cast<std::size_t>(symbol->addr) + count > 0xE000) {
            error = std::format("WRAM range {} + {} leaves guest WRAM", name, count);
            return false;
        }
        result.clear();
        result.reserve(count);
        for (std::size_t offset = 0; offset < count; ++offset)
            result.push_back(machine_.peek(static_cast<std::uint16_t>(symbol->addr + offset)));
        return true;
    }

  private:
    const ffa::gb::Machine& machine_;
    const ffa::gb::SymbolTable& symbols_;
};

void write_array(std::ostream& output, const std::vector<std::uint8_t>& values) {
    output << '[';
    for (std::size_t index = 0; index < values.size(); ++index) {
        if (index != 0) output << ',';
        output << static_cast<unsigned>(values[index]);
    }
    output << ']';
}

std::uint16_t little_u16(const std::vector<std::uint8_t>& bytes) {
    return static_cast<std::uint16_t>(bytes[0] | static_cast<std::uint16_t>(bytes[1]) << 8);
}

std::uint32_t little_u24(const std::vector<std::uint8_t>& bytes) {
    return static_cast<std::uint32_t>(bytes[0]) | static_cast<std::uint32_t>(bytes[1]) << 8 |
           static_cast<std::uint32_t>(bytes[2]) << 16;
}

bool fill_range(ffa::gb::Machine& machine, const ffa::gb::SymbolTable& symbols, std::string_view name,
                std::size_t count, std::uint8_t value, std::string& error) {
    const auto* symbol = symbols.find(name);
    if (!symbol || !symbol->is_wram() || static_cast<std::size_t>(symbol->addr) + count > 0xE000) {
        error = std::format("cannot prepare bounded WRAM range {} + {}", name, count);
        return false;
    }
    for (std::size_t offset = 0; offset < count; ++offset)
        machine.poke(static_cast<std::uint16_t>(symbol->addr + offset), value);
    return true;
}

bool invoke_routine(ffa::gb::Machine& machine, const ffa::gb::SymbolTable& symbols, std::string_view name,
                    std::uint8_t expected_bank, std::string& error) {
    const auto* routine = symbols.find(name);
    if (!routine || !routine->is_rom() || routine->bank != expected_bank) {
        error = std::format("{} is not the expected bank-{:02x} ROM symbol", name, expected_bank);
        return false;
    }
    machine.poke(0xC000, expected_bank);
    machine.poke(0x2100, expected_bank);
    auto input = machine.registers();
    input.sp   = 0xDFF0;
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine->addr, input, 200'000, returned, error);
}

bool observe(ffa::gb::Machine& machine, const ffa::gb::SymbolTable& symbols, std::ostream& output,
             std::string_view rom_sha1, std::string& error) {
    // Both loops deliberately start nonzero. A broken clear loop must produce a visible mismatch,
    // rather than passing because SameBoy happened to initialize its RAM to zero.
    if (!fill_range(machine, symbols, "wItemInventoryAmount", 0x2E, 0xA5, error) ||
        !fill_range(machine, symbols, "wItemInventory", 0x2E, 0x5A, error) ||
        !fill_range(machine, symbols, "wScriptFlags", 16, 0x3C, error))
        return false;

    const auto* status_symbol = symbols.find("wStatusEffect");
    if (!status_symbol || !status_symbol->is_wram()) {
        error = "required WRAM symbol wStatusEffect is missing";
        return false;
    }
    // In the real call path Init has already cleared boot WRAM. calulateAPDP runs before this
    // routine's later status clear and intentionally returns early for Moog, so a raw SameBoy RAM
    // byte here would turn the fixture into a host-memory lottery instead of the boot call context.
    machine.poke(status_symbol->addr, 0);

    const auto* bank_stack_pointer = symbols.find("hBankStackPointer");
    if (!bank_stack_pointer || !bank_stack_pointer->is_hram()) {
        error = "required HRAM symbol hBankStackPointer is missing";
        return false;
    }
    // The startup routine calls bank-00 helpers which temporarily page bank 08. Reproduce the
    // game's bank stack contract as well as the MBC register; setting only $2100 would make
    // popBankNrAndSwitch restore an unrelated reset byte and execute the middle of another bank.
    machine.poke(bank_stack_pointer->addr, 0);
    if (!invoke_routine(machine, symbols, "initTimerIDsNamesAndScriptFlags", 0, error) ||
        !invoke_routine(machine, symbols, "initStartingStatsAndTimers", 2, error))
        return false;

    GuestStateReader reader(machine, symbols);
    std::vector<std::uint8_t> item_amounts;
    std::vector<std::uint8_t> known_magic;
    std::vector<std::uint8_t> equipment_inventory_powers;
    std::vector<std::uint8_t> equipped_powers;
    std::vector<std::uint8_t> item_inventory;
    std::vector<std::uint8_t> magic_inventory;
    std::vector<std::uint8_t> equipment_inventory;
    std::vector<std::uint8_t> equipped_raw;
    std::vector<std::uint8_t> script_flags;
    std::vector<std::uint8_t> hp;
    std::vector<std::uint8_t> mana;
    std::vector<std::uint8_t> xp;
    std::vector<std::uint8_t> money;
    std::vector<std::uint8_t> next_xp;
    std::vector<std::uint8_t> stats;
    std::uint8_t level       = 0;
    std::uint8_t status      = 0;
    std::uint8_t total_ap    = 0;
    std::uint8_t total_dp    = 0;
    std::uint8_t will_charge = 0;
    if (!reader.bytes("wItemInventoryAmount", 16, item_amounts, error) ||
        !reader.bytes("wKnownMagicSpells", 8, known_magic, error) ||
        !reader.bytes("wEquipmentInventoryPowers", 12, equipment_inventory_powers, error) ||
        !reader.bytes("wEquippedWeaponPower", 6, equipped_powers, error) ||
        !reader.bytes("wItemInventory", 16, item_inventory, error) ||
        !reader.bytes("wMagicInventory", 8, magic_inventory, error) ||
        !reader.bytes("wEquipmentInventory", 12, equipment_inventory, error) ||
        !reader.bytes("wEquippedWeapon", 6, equipped_raw, error) || !reader.bytes("wHPLow", 4, hp, error) ||
        !reader.bytes("wManaLow", 4, mana, error) || !reader.bytes("wXPLow", 3, xp, error) ||
        !reader.bytes("wMoneyLow", 2, money, error) || !reader.bytes("wNextXPLevelLow", 3, next_xp, error) ||
        !reader.bytes("wStatStamina", 4, stats, error) || !reader.bytes("wScriptFlags", 16, script_flags, error) ||
        !reader.byte("wLevel", level, error) || !reader.byte("wStatusEffect", status, error) ||
        !reader.byte("wTotalAP", total_ap, error) || !reader.byte("wTotalDP", total_dp, error) ||
        !reader.byte("wWillCharge", will_charge, error))
        return false;

    output << "{\"schema\":\"ffa.new-game-state/v2\",\"producer\":\"sameboy-byte-identical-guest\","
              "\"rom_sha1\":\""
           << rom_sha1 << "\",\"inventory\":{\"item_amounts\":";
    write_array(output, item_amounts);
    output << ",\"known_magic\":";
    write_array(output, known_magic);
    output << ",\"equipment_powers\":";
    write_array(output, equipment_inventory_powers);
    output << ",\"items\":";
    write_array(output, item_inventory);
    output << ",\"magic\":";
    write_array(output, magic_inventory);
    output << ",\"equipment\":";
    write_array(output, equipment_inventory);
    output << "},\"script_flags\":";
    write_array(output, script_flags);
    output << ",\"equipped_raw\":";
    write_array(output, equipped_raw);
    output << ",\"equipped_powers_raw\":";
    write_array(output, equipped_powers);
    output << std::format(",\"vitals\":{{\"current_hp\":{},\"max_hp\":{},\"current_mana\":{},\"max_mana\":{}}},"
                          "\"stats\":{{\"stamina\":{},\"power\":{},\"wisdom\":{},\"will\":{}}},"
                          "\"progression\":{{\"level\":{},\"experience\":{},\"next_experience\":{},\"money\":{}}},"
                          "\"status\":{},\"will_charge\":{},\"total_ap\":{},\"total_dp\":{}}}\n",
                          little_u16({hp[0], hp[1]}), little_u16({hp[2], hp[3]}), little_u16({mana[0], mana[1]}),
                          little_u16({mana[2], mana[3]}), stats[0], stats[1], stats[2], stats[3], level, little_u24(xp),
                          little_u24(next_xp), little_u16(money), status, will_charge, total_ap, total_dp);
    return true;
}

} // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");
    Options options;
    if (!parse_args(argc, argv, options)) return 2;
    if (options.output.empty()) {
        lucent::error("oracle", "--out is required; refusing to mix machine-readable state with diagnostics");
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
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (!output || !observe(machine, symbols, output, roms.base.sha1, error)) {
        lucent::error("oracle", "{}", error.empty() ? std::format("cannot write {}", options.output.string()) : error);
        return 1;
    }
    lucent::info("oracle", "guest new-game state observed through initStartingStatsAndTimers -> {}",
                 options.output.string());
    return 0;
}
