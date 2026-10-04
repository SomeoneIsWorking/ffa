#include <filesystem>
#include <fstream>
#include <print>
#include <string>
#include <string_view>
#include <vector>

#include "gb/machine.h"
#include "probe/autopilot.h"
#include "probe/explorer.h"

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

// Issue #41: the explorer stalled inside a script and never left the overworld — 622 unstick
// presses, every one of them while the game held the input, and a run that ended still frozen.
//
// A tool that hangs is a failed measurement: those presses produced no movement, and the room count
// the run went on to report was coverage it did not collect. ScriptStallWatch is what makes the
// explorer stop driving and name the construct instead, and these cases are the ones that
// discriminate — each is a real thing that looks like a stall and is not, or a real stall a looser
// test would let through.
//
// The negative cases matter most. A detector keyed on "the game is frozen" refuses on the first
// dialog; an ordinary explore run has 862 of 3000 frames frozen, which is normal play. A detector
// keyed only on "wScriptCommand has not changed" refuses on every long opcode that takes its time.
void test_script_stall_watch() {
    using ffa::probe::ScriptStallWatch;
    using ffa::probe::ScriptState;
    constexpr int kF = ScriptStallWatch::kFrames;

    // A script sitting at one opcode: frozen, nothing moving, command and pointer unchanged.
    const ScriptState held{.command = 0xF4, .window_flags = 0x20, .bank = 0x02, .pointer = 0xD614};
    const auto advance = [](std::uint8_t command) {
        return ScriptState{.command = command, .window_flags = 0x20, .bank = 0x02, .pointer = 0xD614};
    };

    ScriptStallWatch w;
    bool fired = false;
    for (int i = 0; i < kF + 4; ++i) fired |= w.observe_state(held, true, false, false);
    check(fired, "a frozen script whose opcode, pointer and bank never move IS a stall");
    check(w.stalled(), "and the watch says so afterwards, so the explorer stays stopped");

    // The same length of run where the game is simply PLAYING.
    ScriptStallWatch playing;
    fired = false;
    for (int i = 0; i < kF + 4; ++i) fired |= playing.observe_state(held, false, false, false);
    check(!fired, "wMainGameState == $00 is not a stall, however long the script idles");
    check(!playing.stalled(), "and the watch keeps the explorer driving");

    // A dialog: frozen for a long time, but the opcode advances when the button lands. The explorer's
    // own A pulse is what advances a dialog, so this must not trip.
    ScriptStallWatch dialog;
    fired = false;
    for (int i = 0; i < kF + 4; ++i)
        fired |= dialog.observe_state((i % 8) == 0 ? advance(0x05) : held, true, false, false);
    check(!fired, "a dialog the explorer keeps advancing is not a stall");

    // The pointer alone moving is progress. A fade or a shutter runs a long opcode and leaves the
    // command byte alone while the operand pointer advances; refusing on that would refuse on every
    // room transition in the game.
    ScriptStallWatch fade;
    fired = false;
    for (int i = 0; i < kF + 4; ++i) {
        const ScriptState now{
            .command = 0xF4, .window_flags = 0x20, .bank = 0x02, .pointer = static_cast<std::uint16_t>(0xD614 + i)};
        fired |= fade.observe_state(now, true, false, false);
    }
    check(!fired, "a long opcode whose pointer advances is progress, not a stall");

    // A warp: frozen, no opcode running, but the room changes. The construct ended; the player is
    // somewhere new.
    ScriptStallWatch warp;
    fired = false;
    for (int i = 0; i < kF + 4; ++i) fired |= warp.observe_state(held, true, false, i == kF);
    check(!fired, "a room change ends the sequence even with nothing else moving");

    ScriptStallWatch walking;
    fired = false;
    for (int i = 0; i < kF + 4; ++i) fired |= walking.observe_state(held, true, i == kF / 2, false);
    check(!fired, "a frame on which the player moved breaks the run");

    // The FIRST frame can never be a stall: there is no previous frame to be unchanged from, so it is
    // the baseline the run is measured against. `run()` therefore counts consecutive REPEATS, and a
    // stall is kFrames of them.
    ScriptStallWatch first;
    check(!first.observe_state(held, true, false, false), "one frame is never a stall");
    check(first.run() == 0, "and the run length is zero");
    first.observe_state(held, true, false, false);
    check(first.run() == 1, "the second identical frame is the first repeat");

    // One repeat short of the threshold is not a stall, and the length is exact: an off-by-one here
    // would either fire a second early on a real script or miss a real one.
    ScriptStallWatch almost;
    fired = false;
    almost.observe_state(held, true, false, false); // the baseline
    for (int i = 0; i < kF - 2; ++i) fired |= almost.observe_state(held, true, false, false);
    check(!fired, "kFrames-1 repeats is not yet a stall");
    check(almost.run() == kF - 2, "and the run length is exact");
    fired = false;
    for (int i = 0; i < 3; ++i) fired |= almost.observe_state(held, true, false, false);
    check(fired, "the threshold repeat is");

    // Recovery: the sequence restarts from nothing once the script moves again.
    ScriptStallWatch recover;
    for (int i = 0; i < kF - 10; ++i) recover.observe_state(held, true, false, false);
    recover.observe_state(advance(0x06), true, false, false);
    check(!recover.stalled(), "a stalled watch clears when the script engine starts moving again");
    check(recover.run() == 0, "and the run length restarts at zero");
}

} // namespace

int main() {
    test_state_driven_name_entry();
    test_script_stall_watch();
    std::println("{} check(s) run, {} failed", checks, failures);
    return failures == 0 ? 0 : 1;
}
