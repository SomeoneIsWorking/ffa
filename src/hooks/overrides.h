// Native overrides: ROM routines reimplemented in C++ and compared against the original.
//
// This seam is for EVIDENCE and for deliberate change; it is not a migration path to a full port.
// A native body that returns in fewer cycles than the ROM's changes the game even when its answer
// is identical on every call (claim C023, issue #35), so `on` cannot be a faithfulness mode and
// stacking overrides cannot converge on a port. The unit that could is the whole logic tick —
// frontier step `reimpl-tick`. A routine is named by SYMBOL, its body is written in
// C++, and the original stays in the ROM — untouched, still disassembling, still runnable. Which of
// the two runs is a per-routine MODE, chosen at run time:
//
//   off      the ROM runs. The native body is not called at all. The baseline.
//   verify   the ROM runs AND the native body is computed beside it, and the two are compared at
//            the routine's return. Nothing about the game changes; the only output is evidence.
//   on       the native body runs INSTEAD. The instruction fetch at the entry point is answered
//            with `ret`, so control returns to the caller the moment the hook has done the work.
//
// `verify` is the whole point of the design. A native body that is merely plausible is worthless,
// and an override that silently diverges from the code it replaced is worse than no override — the
// game keeps running and produces a subtly different world. Verify mode runs the two side by side
// over real play and reports, with a denominator: how many calls were seen, how many agreed, and
// exactly which registers differed on the ones that did not.
//
// ── `on` IS NOT A REWARD FOR A CLEAN VERIFY, and this file used to say that it was ─────────────
//
// The contract above used to end "A routine is only promoted to `on` after a session in verify with
// zero mismatches over a non-zero number of calls". That rule is FALSE, and issue #35 is the run
// that falsified it: MultiplyHL_by_A's body agreed with the ROM on 354 of 354 calls across both
// fixtures — every register, the flags included — and switching it `on` still changed the game,
// because the native body plus a synthesised `ret` costs 16 cycles where the ROM's loop costs about
// 376, and this game's frame is partly gated on the beam (the rLY deadline sites) and partly on how
// many logic ticks a frame gets. A clean verify says the body computes the same ANSWER. It says
// nothing about cycles, and cycles are the whole of the difference.
//
// So `on` is not reachable for a body that has not declared itself a deliberate behaviour change
// (`Routine::changes_behaviour`). A body that is per-call identical has nothing to change, and the
// only thing switching it on can do is make the game wrong — which is why the mode is refused
// rather than offered with a warning attached.
//
// WHAT AN OVERRIDE MUST REPRODUCE. Everything the caller can observe: every register including F,
// and every byte of memory the routine writes. Not "the answer in HL" — the flags too, because the
// caller may branch on them and nothing says which ones it reads.
//
// WHAT THE GATE ACTUALLY COMPARES, AND WHAT IT DOES NOT. Four register pairs at the routine's
// return: AF, BC, DE, HL. That is all. There is no memory comparison, no OAM or HRAM comparison,
// and no frame comparison — not in the hook, not in scripts/check-overrides.sh, not in the unit
// test. (This header used to claim it "compares the whole frame". It never did, and a contract
// that overstates its own gate is worse than no contract: it tells the next author their work was
// checked when it was not.)
//
// The consequence, stated plainly because `Body` is handed a `gb::Machine&` specifically so a
// routine CAN touch memory: the first override that writes to memory will be validated by a gate
// structurally blind to its main effect, and will pass. Do not add one until the comparison covers
// what it writes. MultiplyHL_by_A is safe under this gate only because it touches no memory at all.
//
// Timing is a separate gap and a known one: a native body plus a synthesised `ret` takes 16 cycles
// where the original took hundreds. See claim C023 and issue #35 — `verify` is unaffected (the ROM
// still runs), but `on` diverges, and nothing here is cycle-faithful.
#pragma once

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

#include "gb/machine.h"

namespace ffa::gb {
class SymbolTable;
}

namespace ffa::hooks {

enum class Mode : std::uint8_t { kOff, kVerify, kOn };

const char* mode_name(Mode mode);
bool parse_mode(std::string_view text, Mode& out);

// A native body. It is handed the registers as the routine was entered and mutates them into the
// state the routine would have left behind; `machine` is there for routines that touch memory.
//
// A body MUST NOT WRITE GUEST MEMORY IN VERIFY MODE. In verify the ROM body is the one that counts
// and the native body is only predicting, but it is handed the LIVE machine in both modes — so a
// write while "only predicting" corrupts the very baseline the comparison is made against and
// produces a green gate on a poisoned run. There is no isolation enforcing this yet; the proper
// fix is a copy-on-write memory view for verify, or a `const Machine&` in verify with writes
// declared to the harness rather than performed.
// It must not advance the program counter or the stack pointer — returning is the mechanism's job,
// not the body's.
using Body = void (*)(gb::Machine::Registers& regs, gb::Machine& machine);

struct Routine {
    const char* symbol; // the entry label, as it appears in rom.sym
    const char* what;   // one line: what the routine computes
    Body body;
    // TRUE only for a body that is SUPPOSED to change the game. `on` is refused for anything else,
    // because a body which agrees with the ROM on every call has nothing to change and the only
    // observable effect of switching it in is its cycle count — which this port does not model and
    // which the game does observe. See the mode table above and issue #35.
    bool changes_behaviour = false;
};

// Every routine that has a native body. Adding one here and nothing else is enough to make it
// available to --override; it starts in `off`.
std::vector<Routine> routines();

class Overrides {
  public:
    // Resolves every routine's symbol. A symbol that is not in the table is a HARD failure naming
    // it: an override bound to address 0 would hook the boot vector.
    bool bind(const gb::SymbolTable& symbols, std::string& error);

    // Returns false and names the routine if `symbol` has no native body, or if `mode` is `on` for
    // a routine that does not declare `changes_behaviour` — a per-call-identical body is not a
    // transparent replacement and must not be offered as one.
    bool set_mode(std::string_view symbol, Mode mode, std::string& error);
    // The same rule for the `*=mode` form. Returns false and names what was refused.
    bool set_all(Mode mode, std::string& error);

    // What `symbol` is actually set to, kOff if it has no native body. Exists because a REFUSAL has
    // to be observable as one: set_mode() returning false says the mode was not accepted, and this
    // says what the routine is running as instead.
    Mode mode_of(std::string_view symbol) const;

    // Installs the execute hook and the ret stubs matching the current modes. Call after every
    // mode change.
    void install(gb::Machine& machine);

    // Counts, with their denominators, for every routine that is not off.
    void report() const;

    // For the gate: how many calls were compared and how many disagreed, across all routines.
    std::uint64_t verified_calls() const;
    std::uint64_t mismatches() const;

  private:
    struct Entry {
        Routine routine{};
        std::uint16_t address = 0;
        Mode mode             = Mode::kOff;
        // verify mode: a call in flight. The routine can be re-entered (an interrupt during it, or
        // recursion), so these are a stack and each is matched by BOTH the return address and the
        // stack pointer it will have when it returns.
        struct Pending {
            std::uint16_t return_addr = 0;
            std::uint16_t return_sp   = 0;
            gb::Machine::Registers predicted{};
            gb::Machine::Registers entered{};
        };
        std::vector<Pending> pending;
        std::uint64_t calls = 0, compared = 0, mismatched = 0, replaced = 0;
        std::uint64_t abandoned = 0; // entered, never seen to return — reported, not ignored
        std::string first_mismatch;
    };

    void on_instruction(gb::Machine& machine, std::uint16_t pc);

    std::vector<Entry> entries_;
    bool bound_ = false;
};

} // namespace ffa::hooks
