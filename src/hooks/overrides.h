// Native overrides: ROM routines reimplemented in C++, one at a time.
//
// This is the seam the port migrates across. A routine is named by SYMBOL, its body is written in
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
// exactly which registers differed on the ones that did not. A routine is only promoted to `on`
// after a session in verify with zero mismatches over a non-zero number of calls.
//
// WHAT AN OVERRIDE MUST REPRODUCE. Everything the caller can observe: every register including F,
// and every byte of memory the routine writes. Not "the answer in HL" — the flags too, because the
// caller may branch on them and nothing says which ones it reads. Timing is the one thing an
// override does NOT reproduce: a native body plus a synthesised `ret` takes 16 cycles where the
// original took hundreds. That is a real difference, it is why the A/B gate compares the whole
// frame and not just the registers, and it is recorded rather than hidden.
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

enum class Mode { kOff, kVerify, kOn };

const char* mode_name(Mode mode);
bool parse_mode(std::string_view text, Mode& out);

// A native body. It is handed the registers as the routine was entered and mutates them into the
// state the routine would have left behind; `machine` is there for routines that touch memory.
// It must not advance the program counter or the stack pointer — returning is the mechanism's job,
// not the body's.
using Body = void (*)(gb::Machine::Registers& regs, gb::Machine& machine);

struct Routine {
    const char* symbol;   // the entry label, as it appears in rom.sym
    const char* what;     // one line: what the routine computes
    Body body;
};

// Every routine that has a native body. Adding one here and nothing else is enough to make it
// available to --override; it starts in `off`.
std::vector<Routine> routines();

class Overrides {
 public:
    // Resolves every routine's symbol. A symbol that is not in the table is a HARD failure naming
    // it: an override bound to address 0 would hook the boot vector.
    bool bind(const gb::SymbolTable& symbols, std::string& error);

    // Returns false and names the routine if `symbol` has no native body.
    bool set_mode(std::string_view symbol, Mode mode, std::string& error);
    void set_all(Mode mode);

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
        Mode mode = Mode::kOff;
        // verify mode: a call in flight. The routine can be re-entered (an interrupt during it, or
        // recursion), so these are a stack and each is matched by BOTH the return address and the
        // stack pointer it will have when it returns.
        struct Pending {
            std::uint16_t return_addr = 0;
            std::uint16_t return_sp = 0;
            gb::Machine::Registers predicted{};
            gb::Machine::Registers entered{};
        };
        std::vector<Pending> pending;
        std::uint64_t calls = 0, compared = 0, mismatched = 0, replaced = 0;
        std::uint64_t abandoned = 0;   // entered, never seen to return — reported, not ignored
        std::string first_mismatch;
    };

    void on_instruction(gb::Machine& machine, std::uint16_t pc);

    std::vector<Entry> entries_;
    bool bound_ = false;
};

}  // namespace ffa::hooks
