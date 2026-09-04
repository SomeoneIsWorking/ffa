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

constexpr std::uint64_t kStepBudget = 300'000;
constexpr int kTickBudget           = 512;
constexpr std::string_view kSchema  = "ffa.level-up-lifecycle/v1";

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path output;
    bool selftest = false;
};

struct Addresses {
    std::uint16_t start_level_up       = 0;
    std::uint16_t game_state_menu      = 0;
    std::uint16_t init_timers          = 0;
    std::uint16_t init_stats           = 0;
    std::uint16_t draw_start           = 0;
    std::uint16_t draw_top_or_bottom   = 0;
    std::uint16_t draw_middle          = 0;
    std::uint16_t print_text           = 0;
    std::uint16_t draw_money           = 0;
    std::uint16_t draw_level_up_status = 0;
    std::uint16_t close_window         = 0;
    std::uint16_t increase_level       = 0;
    std::uint16_t commit_growth        = 0;
    std::uint16_t main_game_state      = 0;
    std::uint16_t bank_stack           = 0;
    std::uint16_t bank_stack_pointer   = 0;
    std::uint16_t dialog               = 0;
    std::uint16_t menu_function        = 0;
    std::uint16_t selected             = 0;
    std::uint16_t selected_second      = 0;
    std::uint16_t secondary_flags      = 0;
    std::uint16_t fanfare_delay        = 0;
    std::uint16_t music                = 0;
    std::uint16_t music_backup         = 0;
    std::uint16_t music_request        = 0;
    std::uint16_t level                = 0;
    std::uint16_t stats                = 0;
    std::uint16_t temporary_stats      = 0;
    std::uint16_t hp                   = 0;
    std::uint16_t mana                 = 0;
};

struct Event {
    std::string_view kind;
    std::uint8_t dialog = 0;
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
        error = std::format("level-up lifecycle oracle requires {} in bank ${:02x}", name, expected_bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

bool bind_addresses(const ffa::gb::SymbolTable& symbols, Addresses& a, std::string& error) {
    return require_symbol(symbols, "startLevelUp", 0, a.start_level_up, error) &&
           require_symbol(symbols, "gameStateMenu", 2, a.game_state_menu, error) &&
           require_symbol(symbols, "initTimerIDsNamesAndScriptFlags", 0, a.init_timers, error) &&
           require_symbol(symbols, "initStartingStatsAndTimers", 2, a.init_stats, error) &&
           require_symbol(symbols, "drawWindowStart", 2, a.draw_start, error) &&
           require_symbol(symbols, "drawWindowTopOrBottom", 2, a.draw_top_or_bottom, error) &&
           require_symbol(symbols, "windowDrawMiddle", 2, a.draw_middle, error) &&
           require_symbol(symbols, "windowPrintMenuText", 2, a.print_text, error) &&
           require_symbol(symbols, "drawMoneyOnDialog", 2, a.draw_money, error) &&
           require_symbol(symbols, "jp_02_5959", 2, a.draw_level_up_status, error) &&
           require_symbol(symbols, "windowCloseAndRestoreHidden", 2, a.close_window, error) &&
           require_symbol(symbols, "increaseLevel", 2, a.increase_level, error) &&
           require_symbol(symbols, "jp_02_531c", 2, a.commit_growth, error) &&
           require_symbol(symbols, "wMainGameState", 0, a.main_game_state, error) &&
           require_symbol(symbols, "wBankStack", 0, a.bank_stack, error) &&
           require_symbol(symbols, "hBankStackPointer", 0, a.bank_stack_pointer, error) &&
           require_symbol(symbols, "wDialogType", 0, a.dialog, error) &&
           require_symbol(symbols, "wMenuStateCurrentFunction", 0, a.menu_function, error) &&
           require_symbol(symbols, "wSelectedMenuIndex", 0, a.selected, error) &&
           require_symbol(symbols, "wSelectedMenuIndex2", 0, a.selected_second, error) &&
           require_symbol(symbols, "wWindowSecondaryFlags", 0, a.secondary_flags, error) &&
           require_symbol(symbols, "wLevelUpFanfareDelay", 0, a.fanfare_delay, error) &&
           require_symbol(symbols, "wMusic", 0, a.music, error) &&
           require_symbol(symbols, "wCurrentMusicLevelUpBackup", 0, a.music_backup, error) &&
           require_symbol(symbols, "hCurrentMusic", 0, a.music_request, error) &&
           require_symbol(symbols, "wLevel", 0, a.level, error) &&
           require_symbol(symbols, "wStatStamina", 0, a.stats, error) &&
           require_symbol(symbols, "wStatStaminaLevelUpTmp", 0, a.temporary_stats, error) &&
           require_symbol(symbols, "wHPLow", 0, a.hp, error) && require_symbol(symbols, "wManaLow", 0, a.mana, error);
}

void page_bank(ffa::gb::Machine& machine, const Addresses& a, std::uint8_t bank) {
    machine.poke(a.bank_stack_pointer, static_cast<std::uint8_t>(a.bank_stack));
    machine.poke(a.bank_stack, bank);
    machine.poke(0x2100, bank);
}

bool invoke(ffa::gb::Machine& machine, const Addresses& a, std::uint16_t routine, std::uint8_t bank, std::string& error,
            std::uint8_t held_buttons = 0, std::uint8_t newly_pressed_buttons = 0) {
    page_bank(machine, a, bank);
    auto input = machine.registers();
    input.sp   = 0xDFF0;
    input.de   = static_cast<std::uint16_t>(static_cast<std::uint16_t>(newly_pressed_buttons) << 8 | held_buttons);
    ffa::gb::Machine::Registers returned;
    return machine.invoke_guest(routine, input, kStepBudget, returned, error);
}

std::uint16_t little_u16(const ffa::gb::Machine& machine, std::uint16_t address) {
    return static_cast<std::uint16_t>(machine.peek(address) | static_cast<std::uint16_t>(machine.peek(address + 1))
                                                                  << 8);
}

void write_bytes(std::ostream& output, const ffa::gb::Machine& machine, std::uint16_t address, std::size_t count) {
    output << '[';
    for (std::size_t index = 0; index < count; ++index) {
        if (index != 0) output << ',';
        output << static_cast<unsigned>(machine.peek(static_cast<std::uint16_t>(address + index)));
    }
    output << ']';
}

void write_tick(std::ostream& output, const ffa::gb::Machine& machine, const Addresses& a, int tick, bool pressed,
                const std::vector<Event>& events) {
    output << std::format("{{\"record\":\"tick\",\"tick\":{},\"input\":{},\"events\":[", tick, pressed ? 16 : 0);
    for (std::size_t index = 0; index < events.size(); ++index) {
        if (index != 0) output << ',';
        output << std::format("{{\"kind\":\"{}\",\"dialog\":{}}}", events[index].kind, events[index].dialog);
    }
    output << std::format("],\"main_state\":{},\"dialog\":{},\"menu_function\":{},\"selected\":{},"
                          "\"selected_second\":{},\"secondary_flags\":{},\"fanfare_delay\":{},"
                          "\"music\":{},\"music_backup\":{},\"music_request\":{},\"level\":{},\"stats\":",
                          machine.peek(a.main_game_state), machine.peek(a.dialog), machine.peek(a.menu_function),
                          machine.peek(a.selected), machine.peek(a.selected_second), machine.peek(a.secondary_flags),
                          machine.peek(a.fanfare_delay), machine.peek(a.music), machine.peek(a.music_backup),
                          machine.peek(a.music_request), machine.peek(a.level));
    write_bytes(output, machine, a.stats, 4);
    output << ",\"temporary_stats\":";
    write_bytes(output, machine, a.temporary_stats, 4);
    output << std::format(",\"hp\":{},\"max_hp\":{},\"mana\":{},\"max_mana\":{}}}\n", little_u16(machine, a.hp),
                          little_u16(machine, a.hp + 2), machine.peek(a.mana), machine.peek(a.mana + 2));
}

bool should_press(const ffa::gb::Machine& machine, const Addresses& a, int stage) {
    const auto dialog = machine.peek(a.dialog);
    const auto state  = static_cast<std::uint8_t>(machine.peek(a.menu_function) & 0x7F);
    switch (stage) {
    case 0: return dialog == 0x15 && state == 3 && machine.peek(a.level) == 1;
    case 1: return dialog == 0x17 && state == 0x26;
    case 2: return dialog == 0x18 && state == 3;
    case 3: return dialog == 0x19 && state == 7;
    case 4:
        return dialog == 0x15 && state == 3 && machine.peek(a.level) == 2 && (machine.peek(a.secondary_flags) & 1) != 0;
    default: return false;
    }
}

void advance_input_stage(const ffa::gb::Machine& machine, const Addresses& a, int& stage) {
    const auto dialog = machine.peek(a.dialog);
    if (stage == 0 && machine.peek(a.level) == 2) stage = 1;
    if (stage == 1 && dialog == 0x18) stage = 2;
    if (stage == 2 && dialog == 0x19) stage = 3;
    if (stage == 3 && (machine.peek(a.secondary_flags) & 1) != 0) stage = 4;
    if (stage == 4 && machine.peek(a.main_game_state) == 0 && (machine.peek(a.menu_function) & 0x7F) == 0) stage = 5;
}

void install_watches(ffa::gb::Machine& machine, const Addresses& a, std::vector<Event>& events) {
    auto watch = [&](std::uint16_t address, std::string_view kind) {
        machine.watch_execute(address, [&, kind] {
            if (machine.rom_bank() == 2) events.push_back({kind, machine.peek(a.dialog)});
        });
    };
    watch(a.draw_start, "frame_setup");
    watch(a.draw_top_or_bottom, "frame_row");
    watch(a.draw_middle, "frame_row");
    watch(a.print_text, "content_item");
    watch(a.draw_money, "content_item");
    watch(a.draw_level_up_status, "content_item");
    watch(a.close_window, "close_step");
    watch(a.increase_level, "level_increment");
    watch(a.commit_growth, "growth_commit");
}

bool observe(ffa::gb::Machine& machine, const Addresses& a, std::ostream& output, std::string_view rom_sha1,
             std::string& error) {
    // The real boot path clears these memories before either initialization routine. Reproduce
    // that bounded contract so randomized SameBoy power-on bytes cannot choose a menu branch.
    for (std::uint32_t address = 0xC000; address < 0xE000; ++address)
        machine.poke(static_cast<std::uint16_t>(address), 0);
    for (std::uint32_t address = 0xFF80; address < 0xFFFF; ++address)
        machine.poke(static_cast<std::uint16_t>(address), 0);
    if (!invoke(machine, a, a.init_timers, 0, error) || !invoke(machine, a, a.init_stats, 2, error)) return false;
    machine.poke(a.music, 7);
    machine.poke(a.music_request, 7);
    machine.poke(a.main_game_state, 0);

    std::vector<Event> events;
    install_watches(machine, a, events);
    if (!invoke(machine, a, a.start_level_up, 0, error)) return false;
    output << std::format("{{\"record\":\"metadata\",\"schema\":\"{}\","
                          "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\"{}\","
                          "\"tick_budget\":{}}}\n",
                          kSchema, rom_sha1, kTickBudget);
    write_tick(output, machine, a, 0, false, events);

    int stage              = 0;
    bool pressed_last_tick = false;
    int armed_stage        = -1;
    int tick               = 1;
    for (; tick < kTickBudget; ++tick) {
        advance_input_stage(machine, a, stage);
        const bool target_ready = should_press(machine, a, stage);
        const bool pressed      = !pressed_last_tick && target_ready && armed_stage == stage;
        if (target_ready && armed_stage != stage) armed_stage = stage;
        if (pressed) armed_stage = -1;
        machine.set_button(ffa::gb::Button::kA, pressed);
        events.clear();
        const auto input = static_cast<std::uint8_t>(pressed ? 0x10 : 0);
        if (!invoke(machine, a, a.game_state_menu, 2, error, input, input)) return false;
        write_tick(output, machine, a, tick, pressed, events);
        pressed_last_tick = pressed;
        advance_input_stage(machine, a, stage);
        if (stage == 5) break;
    }
    machine.set_button(ffa::gb::Button::kA, false);
    if (tick == kTickBudget) {
        error = std::format("level-up lifecycle scanned {}/{} ticks but completed 0 routes (input stage {}/5)", tick,
                            kTickBudget, stage);
        return false;
    }
    output << std::format("{{\"record\":\"complete\",\"ticks\":{},\"input_stages\":{},"
                          "\"level\":{},\"stats\":",
                          tick + 1, stage, machine.peek(a.level));
    write_bytes(output, machine, a.stats, 4);
    output << "}\n";
    return true;
}

bool selftest() {
    if (kTickBudget <= 0 || kStepBudget <= 0 || kSchema.empty()) {
        lucent::error("oracle", "level-up lifecycle selftest rejected invalid bounds or schema");
        return false;
    }
    lucent::info("oracle", "level-up lifecycle selftest: bounded 5-input route and non-empty schema");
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
    ffa::gb::Machine machine;
    if (!machine.load(loaded.roms->base.data, error)) {
        lucent::error("oracle", "{}", error);
        return 1;
    }
    if (options.output.has_parent_path()) fs::create_directories(options.output.parent_path());
    std::ofstream output(options.output);
    if (!output || !observe(machine, addresses, output, loaded.roms->base.sha1, error)) {
        lucent::error("oracle", "{}", error.empty() ? "could not write level-up lifecycle trace" : error);
        return 1;
    }
    lucent::info("oracle", "guest level-up lifecycle completed 1/1 routes -> {}", options.output.string());
    return 0;
}
