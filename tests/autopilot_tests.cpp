#include <filesystem>
#include <fstream>
#include <print>
#include <string>
#include <string_view>
#include <vector>

#include "gb/machine.h"
#include "probe/autopilot.h"

namespace {

int checks   = 0;
int failures = 0;

void check(bool condition, std::string_view description) {
    ++checks;
    if (!condition) {
        ++failures;
        std::println("FAIL  {}", description);
    }
}

void test_state_driven_name_entry() {
    const auto path = std::filesystem::current_path() / "scratch/tests/autopilot-tests.sym";
    std::filesystem::create_directories(path.parent_path());
    std::ofstream(path) << "00:c100 wDialogType\n00:c101 wNameEntryNameLength\n00:c102 wMainGameState\n";

    ffa::gb::SymbolTable symbols;
    std::string error;
    check(symbols.load(path, error), "autopilot fixture symbols load");

    ffa::probe::Autopilot autopilot;
    check(autopilot.bind(symbols, error), "autopilot binds its state symbols");

    ffa::gb::Machine machine;
    check(machine.load(std::vector<std::uint8_t>(32 * 1024), error), "autopilot fixture machine loads");
    autopilot.apply(machine, 0);
    check(machine.buttons() == 0, "autopilot does not press a menu button outside name entry");

    machine.poke(0xc100, 0x1e);
    machine.poke(0xc101, 0);
    machine.poke(0xc102, 0x0f);
    autopilot.apply(machine, 1);
    check(machine.buttons() == (1u << static_cast<int>(ffa::gb::Button::kA)),
          "name entry selects a letter when the source reports an empty name");

    autopilot.apply(machine, 2);
    check(machine.buttons() == (1u << static_cast<int>(ffa::gb::Button::kA)),
          "letter selection stays held until the source reports acceptance");
    machine.poke(0xc101, 1);
    autopilot.apply(machine, 3);
    check(machine.buttons() == (1u << static_cast<int>(ffa::gb::Button::kStart)),
          "name entry confirms only after the source reports a non-empty name");

    autopilot.apply(machine, 4);
    check(machine.buttons() == (1u << static_cast<int>(ffa::gb::Button::kStart)),
          "confirmation is pulsed again while the source menu remains open");
    machine.poke(0xc100, 0);
    autopilot.apply(machine, 5);
    check(!autopilot.name_confirmed(), "autopilot keeps the second source name page in the opening phase");

    machine.poke(0xc100, 0x1e);
    machine.poke(0xc101, 0);
    autopilot.apply(machine, 6);
    machine.poke(0xc101, 1);
    autopilot.apply(machine, 7);
    machine.poke(0xc100, 0);
    machine.poke(0xc102, 0);
    autopilot.apply(machine, 8);
    check(autopilot.name_confirmed(), "autopilot observes the source dismissal after both names");

    std::filesystem::remove(path);
}

} // namespace

int main() {
    test_state_driven_name_entry();
    std::println("{} check(s) run, {} failed", checks, failures);
    return failures == 0 ? 0 : 1;
}
