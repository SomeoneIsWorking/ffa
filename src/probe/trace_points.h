// Watch the guest's registers at chosen addresses, read-only.
//
// WHY THIS EXISTS. Reading the listing tells you what the code WOULD do. When that disagrees with
// what the game demonstrably DID, more reading is the wrong tool — every static path traced ends
// the same way, and the error is in a value, not in the control flow. Issue #36 is exactly that
// shape: the RLE door path traces to "blocked" for 17 moves the player plainly made, and two
// rounds of re-reading (and one confidently wrong root cause) failed to find which value is off.
// The way out is to stop inferring the values and look at them.
//
// READ-ONLY, AND THAT IS THE WHOLE DESIGN. This never writes a register, never answers a fetch,
// never changes a cycle count. SameBoy invokes the execution callback AFTER the opcode's
// cycle_read, so observing costs the guest nothing — unlike an override, which is why claim C023
// does not apply here and why this can be trusted on a run whose behaviour is the thing in
// question. If a trace point ever needs to CHANGE something, it belongs in src/hooks/, not here.
#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <vector>

#include "gb/machine.h"

namespace ffa::gb {
class SymbolTable;
}

namespace ffa::probe {

struct TracePoint {
    std::uint16_t addr = 0;
    // WHICH BANK, or -1 for "any". A 16-bit address in the $4000-$7FFF window exists in every
    // bank, so an unqualified point in the 64-bank DX image fires mostly in routines that merely
    // share the offset: tracing $4009 to find the DX tile-class writer in bank $13 returned a
    // steady stream of hits from banks $14 and $0f and none from $13. Unqualified stays the
    // default because bank 0 code and the base image do not need it.
    int bank = -1;
    std::string label;          // the symbol or literal the user asked for
    std::uint64_t hits = 0;
    std::uint64_t hits_other_bank = 0;   // matched the address in a bank the user excluded
};

class TracePoints {
 public:
    // Each spec is `SYMBOL`, `$HEX`, or `BB:$HEX` / `BB:HEX` to pin it to ROM bank BB (hex).
    // A symbol that does not resolve is a hard failure naming it:
    // a trace point silently bound to nothing reports "never hit", which reads as a fact about the
    // game rather than a typo.
    bool bind(const std::vector<std::string>& specs, const gb::SymbolTable& syms,
              std::string& error);

    bool empty() const { return points_.empty(); }

    // Install on the machine. Any existing execute hook is replaced, so this and native overrides
    // cannot both be active — the caller is told rather than one silently winning.
    void install(gb::Machine& machine);

    // `limit` lines per point. Capped by NOVELTY, not by a plain counter: the first `limit` hits
    // are printed AND so is every hit whose register set differs from the last one printed. A flat
    // cap is how "showed 4 of 78,278 events" turns into a wrong conclusion about the other 78,274.
    void set_limit(std::uint64_t limit) { limit_ = limit; }

    // Watch guest ADDRESSES for writes, reporting the PC that did it. Answers the question
    // execution tracing structurally cannot — "who changed this byte" — which is exactly where
    // issue #37 stalled: all 33 instructions that store to wMainGameState were traced, none of
    // them runs, and the value changes anyway, so the write is indirect and unfindable by search.
    //
    // Only VALUE CHANGES are reported, not every write. A byte rewritten with what it already held
    // is noise, and the interesting event is almost always the transition.
    bool watch(const std::vector<std::string>& specs, const gb::SymbolTable& syms,
               std::string& error);
    void install_watch(gb::Machine& machine);
    bool watching() const { return !watches_.empty(); }

    void report() const;

 private:
    struct State {
        TracePoint pt;
        std::uint64_t printed = 0;
        bool have_last = false;
        gb::Machine::Registers last{};
    };
    struct Watch {
        std::uint16_t addr = 0;
        std::string label;
        std::uint64_t writes = 0;
        std::uint64_t changes = 0;
        std::uint64_t printed = 0;
        bool have_last = false;
        std::uint8_t last = 0;
        // WHO wrote it, keyed (bank << 16) | pc, with a count each. A watch exists to answer
        // "who changed this byte", so the axis novelty has to be measured on is the WRITER — a flat
        // cap showed 8 of 4025 changes to $ff69, all from the same uploader, and so could not name
        // the one caller that mattered (issue #54). Every distinct writer now prints once however
        // late it appears, and the summary lists them all with counts.
        std::map<std::uint32_t, std::uint64_t> writers;
    };
    std::vector<Watch> watches_;
    std::vector<State> points_;
    std::uint64_t limit_ = 8;
};

}  // namespace ffa::probe
