#include "hooks/overrides.h"

#include <format>

#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::hooks {
namespace {

// ── SM83 flag helpers ───────────────────────────────────────────────────────────────────────────
// A native body has to reproduce F, not just the answer, so the arithmetic is written the way the
// hardware does it rather than the way C++ would prefer. Z=$80 N=$40 H=$20 C=$10; the low nibble
// does not exist.
constexpr std::uint8_t kZ = 0x80, kN = 0x40, kH = 0x20, kC = 0x10;

std::uint8_t hi(std::uint16_t v) { return static_cast<std::uint8_t>(v >> 8); }
std::uint8_t lo(std::uint16_t v) { return static_cast<std::uint8_t>(v & 0xFF); }
std::uint16_t pack(std::uint8_t h, std::uint8_t l) { return static_cast<std::uint16_t>(h << 8 | l); }

// ADD HL,rr — 16-bit add. Z is PRESERVED, N cleared, H from bit 11, C from bit 15.
std::uint16_t add16(std::uint16_t a, std::uint16_t b, std::uint8_t& f) {
    const std::uint32_t sum = static_cast<std::uint32_t>(a) + b;
    f                       = static_cast<std::uint8_t>((f & kZ) | (((a & 0x0FFF) + (b & 0x0FFF)) > 0x0FFF ? kH : 0) |
                                                        (sum > 0xFFFF ? kC : 0));
    return static_cast<std::uint16_t>(sum);
}

// RLCA — rotate A left, bit 7 into carry AND into bit 0. On this CPU it clears Z, unlike the Z80.
std::uint8_t rlca(std::uint8_t a, std::uint8_t& f) {
    const bool carry = (a & 0x80) != 0;
    f                = carry ? kC : 0;
    return static_cast<std::uint8_t>((a << 1) | (carry ? 1 : 0));
}

// DEC r8 — C is preserved, N set, H on a borrow out of bit 4.
std::uint8_t dec8(std::uint8_t v, std::uint8_t& f) {
    const std::uint8_t out = static_cast<std::uint8_t>(v - 1);
    f = static_cast<std::uint8_t>((out == 0 ? kZ : 0) | kN | ((v & 0x0F) == 0 ? kH : 0) | (f & kC));
    return out;
}

// ── the routines ────────────────────────────────────────────────────────────────────────────────

// MultiplyHL_by_A (bank00 $2b7b) — HL = HL * A, the low 16 bits.
//
//     ld E,L / ld D,H / ld HL,0 / ld B,8
//   .loop:
//     add HL,HL / rlca / jr NC,+ / add HL,DE
//   +: dec B / jr NZ,.loop
//     ret
//
// Written as the same shift-and-add loop rather than as `hl * a`, because the observable result is
// not only the product: DE ends up holding the original HL, B ends up 0, A comes back round to its
// starting value after eight rotations, and F is left by the final `dec B` with the carry from
// whichever add ran last. A caller may read any of those. The loop is also, per instruction, what
// the ROM does — which is what makes it checkable line against line.
void multiply_hl_by_a(gb::Machine::Registers& r, gb::Machine&) {
    std::uint8_t a = hi(r.af), f = lo(r.af) & 0xF0;
    r.de           = r.hl;
    r.hl           = 0;
    std::uint8_t b = 8;
    do {
        r.hl = add16(r.hl, r.hl, f);
        a    = rlca(a, f);
        if (f & kC) r.hl = add16(r.hl, r.de, f);
        b = dec8(b, f);
    } while (b != 0);
    r.af = pack(a, f);
    r.bc = pack(b, lo(r.bc));
}

std::string describe(const gb::Machine::Registers& r) {
    return std::format("AF={:04x} BC={:04x} DE={:04x} HL={:04x}", r.af, r.bc, r.de, r.hl);
}

} // namespace

const char* mode_name(Mode mode) {
    switch (mode) {
    case Mode::kOff: return "off";
    case Mode::kVerify: return "verify";
    case Mode::kOn: return "on";
    }
    return "?";
}

bool parse_mode(std::string_view text, Mode& out) {
    if (text == "off") {
        out = Mode::kOff;
        return true;
    }
    if (text == "verify") {
        out = Mode::kVerify;
        return true;
    }
    if (text == "on") {
        out = Mode::kOn;
        return true;
    }
    return false;
}

std::vector<Routine> routines() {
    return {
        // changes_behaviour is FALSE and stays false. This body is a transliteration of the ROM's
        // shift-and-add loop, and it agrees with it on every call measured (354 of 354 across both
        // fixtures). There is nothing for it to change, so `on` is refused for it — see the mode
        // table in the header and issue #35, where switching it on changed the world anyway because
        // the stub costs 16 cycles where the ROM costs about 376.
        {"MultiplyHL_by_A",
         "HL = HL * A, low 16 bits; DE = the original HL, A back where it "
         "started, B = 0, F from the final dec B",
         multiply_hl_by_a, false},
    };
}

bool Overrides::bind(const gb::SymbolTable& symbols, std::string& error) {
    entries_.clear();
    std::string missing;
    for (const Routine& r : routines()) {
        const auto addr = symbols.address_of(r.symbol);
        if (!addr) {
            missing += (missing.empty() ? "" : ", ");
            missing += r.symbol;
            continue;
        }
        Entry e;
        e.routine = r;
        e.address = *addr;
        entries_.push_back(std::move(e));
    }
    if (!missing.empty()) {
        // Not a warning. A hook at an unresolved address is a hook at $0000, which is the boot
        // vector, and it would fire on every reset looking like a wild bug somewhere else.
        error = std::format("native override symbol(s) not in rom.sym: {}. The table has {} symbol(s) from {} — "
                            "run ./scripts/build-rom.sh if it is stale.",
                            missing, symbols.size(), symbols.source().string());
        return false;
    }
    bound_ = true;
    lucent::info("hooks", "{} native override(s) bound, all off", entries_.size());
    for (const Entry& e : entries_)
        lucent::debug("hooks", "  {} at ${:04x} — {}", e.routine.symbol, e.address, e.routine.what);
    return true;
}

bool Overrides::set_mode(std::string_view symbol, Mode mode, std::string& error) {
    for (Entry& e : entries_) {
        if (symbol != e.routine.symbol) continue;
        if (mode == Mode::kOn && !e.routine.changes_behaviour) {
            error = std::format("refusing to switch '{}' ON: its native body is a faithful reimplementation, and "
                                "the only thing running it instead of the ROM changes is its CYCLE COUNT — a "
                                "native body plus a synthesised ret costs 16 cycles where the ROM spends hundreds, "
                                "and this game reads rLY and counts logic ticks per frame. Issue #35 measured that "
                                "a body agreeing on 354 of 354 calls still produced a different world this way. "
                                "Use '=verify' to compare it against the ROM; '=on' is for a body that declares "
                                "itself a deliberate behaviour change.",
                                e.routine.symbol);
            return false;
        }
        e.mode = mode;
        return true;
    }
    std::string known;
    for (const Entry& e : entries_) known += (known.empty() ? "" : ", ") + std::string(e.routine.symbol);
    error = std::format("no native override named '{}'. There {} {}: {}", symbol, entries_.size() == 1 ? "is" : "are",
                        entries_.size(), known.empty() ? "none" : known);
    return false;
}

bool Overrides::set_all(Mode mode, std::string& error) {
    // Same rule as set_mode, and it must refuse rather than half-apply: a `*=on` that quietly set
    // the bodies that declare a change and skipped the rest would leave the run in a mode nobody
    // asked for.
    for (const Entry& e : entries_) {
        if (mode != Mode::kOn || e.routine.changes_behaviour) continue;
        error = std::format("refusing '*=on': '{}' has a faithful native body whose only effect when run instead of "
                            "the ROM is its cycle count (issue #35). Nothing was changed. Use '*=verify'.",
                            e.routine.symbol);
        return false;
    }
    for (Entry& e : entries_) e.mode = mode;
    return true;
}

Mode Overrides::mode_of(std::string_view symbol) const {
    for (const Entry& e : entries_)
        if (symbol == e.routine.symbol) return e.mode;
    return Mode::kOff;
}

void Overrides::install(gb::Machine& machine) {
    if (!bound_) {
        lucent::error("hooks", "install() before bind() — nothing is hooked");
        return;
    }
    std::vector<std::uint16_t> stubs;
    bool any = false;
    for (const Entry& e : entries_) {
        if (e.mode == Mode::kOff) continue;
        any = true;
        if (e.mode == Mode::kOn) stubs.push_back(e.address);
        lucent::info("hooks", "override {} (${:04x}): {}", e.routine.symbol, e.address, mode_name(e.mode));
    }
    machine.set_ret_stubs(stubs);
    if (!any) {
        machine.on_execute({});
        lucent::info("hooks", "every override is off — the ROM runs, nothing is hooked");
        return;
    }
    machine.on_execute([this, &machine](std::uint16_t pc, std::uint8_t) {
        on_instruction(machine, pc);
        return false;
    });
}

void Overrides::on_instruction(gb::Machine& machine, std::uint16_t pc) {
    for (Entry& e : entries_) {
        if (e.mode == Mode::kOff) continue;

        // A call that is coming back. Matched on BOTH the return address and the stack pointer it
        // must have there, so a routine re-entered by an interrupt or by itself pairs up with the
        // right entry rather than with the nearest one.
        if (!e.pending.empty()) {
            const auto regs = machine.registers();
            for (std::size_t i = e.pending.size(); i-- > 0;) {
                const auto& p = e.pending[i];
                if (pc != p.return_addr || regs.sp != p.return_sp) continue;
                ++e.compared;
                // PC and SP are the mechanism's, not the body's, so they are excluded from the
                // comparison; everything the caller can read is included, F included.
                const bool same = regs.af == p.predicted.af && regs.bc == p.predicted.bc && regs.de == p.predicted.de &&
                                  regs.hl == p.predicted.hl;
                if (!same) {
                    ++e.mismatched;
                    if (e.first_mismatch.empty()) {
                        e.first_mismatch = std::format("in {} -> rom {} vs native {}", describe(p.entered),
                                                       describe(regs), describe(p.predicted));
                    }
                    lucent::debug("hooks", "{} MISMATCH: in {} -> rom {} vs native {}", e.routine.symbol,
                                  describe(p.entered), describe(regs), describe(p.predicted));
                }
                e.pending.erase(e.pending.begin() + static_cast<std::ptrdiff_t>(i));
                break;
            }
        }

        if (pc != e.address) continue;
        ++e.calls;
        auto regs          = machine.registers();
        const auto entered = regs;
        e.routine.body(regs, machine);

        if (e.mode == Mode::kOn) {
            // The fetch at this address has already been answered with $c9, so the interpreter is
            // about to execute a `ret`. Leaving PC and SP alone is what makes that return correct.
            regs.pc = entered.pc;
            regs.sp = entered.sp;
            machine.set_registers(regs);
            ++e.replaced;
            continue;
        }

        // verify: the ROM's own body is about to run. Remember what the native one predicted and
        // where the comparison will happen. At entry the stack holds the return address.
        Entry::Pending p;
        p.return_addr = machine.peek16(entered.sp);
        p.return_sp   = static_cast<std::uint16_t>(entered.sp + 2);
        p.predicted   = regs;
        p.entered     = entered;
        // A bound, so a routine entered by a jump (never returning to a matching frame) cannot
        // grow this without limit. Overflow is counted and reported, never silently dropped.
        if (e.pending.size() >= 64) {
            ++e.abandoned;
            e.pending.erase(e.pending.begin());
        }
        e.pending.push_back(p);
    }
}

void Overrides::report() const {
    bool any = false;
    for (const Entry& e : entries_) {
        if (e.mode == Mode::kOff) continue;
        any = true;
        if (e.mode == Mode::kOn) {
            lucent::info("hooks", "{}: ON, {} call(s) served natively", e.routine.symbol, e.replaced);
            continue;
        }
        const std::uint64_t agreed = e.compared - e.mismatched;
        lucent::info("hooks", "{}: VERIFY, {} call(s) entered, {} compared, {} agreed, {} DIFFERED", e.routine.symbol,
                     e.calls, e.compared, agreed, e.mismatched);
        if (e.calls == 0) {
            // The failure this whole report exists to catch. Zero mismatches out of zero calls is
            // not a pass, and must never read like one.
            lucent::warn("hooks",
                         "  {} was never called in this run: the comparison proves NOTHING about "
                         "it. Play through something that uses it, or replay a log that does.",
                         e.routine.symbol);
        }
        if (e.pending.size() > 0 || e.abandoned > 0) {
            lucent::warn("hooks",
                         "  {} call(s) never seen to return ({} dropped when the in-flight list "
                         "filled): those were NOT compared",
                         e.pending.size(), e.abandoned);
        }
        if (e.mismatched > 0) { lucent::error("hooks", "  first mismatch: {}", e.first_mismatch); }
    }
    if (!any) lucent::info("hooks", "no override was enabled this run");
}

std::uint64_t Overrides::verified_calls() const {
    std::uint64_t n = 0;
    for (const Entry& e : entries_)
        if (e.mode == Mode::kVerify) n += e.compared;
    return n;
}

std::uint64_t Overrides::mismatches() const {
    std::uint64_t n = 0;
    for (const Entry& e : entries_) n += e.mismatched;
    return n;
}

} // namespace ffa::hooks
