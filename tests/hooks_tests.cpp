// Native override tests.
//
// These check the PROPERTIES of a native body — the ones that can be stated without the ROM in
// hand. They are deliberately not the whole gate: what finally proves a body correct is running it
// beside the routine it replaces over real play, which is `--overrides verify` and
// scripts/check-overrides.sh. A unit test written by the same hand as the body shares its
// misconceptions; the ROM does not.
//
// What is worth testing here is what a wrong body would still pass a casual glance on: the flags,
// the registers nobody thinks about (DE, B), and the fact that an unknown routine name is refused
// rather than quietly doing nothing.

#include <cstdint>
#include <print>
#include <string>

#include "gb/machine.h"
#include "hooks/overrides.h"

namespace {
int g_checks = 0, g_failures = 0;
void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) { ++g_failures; std::println("FAIL  {}", what); }
}

ffa::hooks::Body body_of(const char* symbol) {
    for (const auto& r : ffa::hooks::routines())
        if (std::string_view(r.symbol) == symbol) return r.body;
    return nullptr;
}
}  // namespace

int main() {
    using Regs = ffa::gb::Machine::Registers;
    // A machine with no ROM: the multiply body never touches memory, and constructing one keeps the
    // body's real signature under test instead of a stripped-down copy of it.
    ffa::gb::Machine machine;

    const ffa::hooks::Body mul = body_of("MultiplyHL_by_A");
    check(mul != nullptr, "MultiplyHL_by_A has a native body");
    if (!mul) return 1;

    // The product, over inputs chosen to include the ones that break a careless implementation:
    // zero, one, the identity, a product that overflows 16 bits, and $ff x $ffff.
    const std::uint16_t hls[] = {0x0000, 0x0001, 0x0002, 0x0037, 0x0100, 0x1234, 0x7FFF, 0xFFFF};
    const std::uint8_t as[] = {0x00, 0x01, 0x02, 0x03, 0x0F, 0x55, 0x80, 0xAA, 0xFF};
    int product_ok = 0, cases = 0;
    for (const std::uint16_t hl : hls) {
        for (const std::uint8_t a : as) {
            ++cases;
            Regs r{};
            r.af = static_cast<std::uint16_t>(a << 8 | 0x00);
            r.bc = 0xBEEF;
            r.de = 0xCAFE;
            r.hl = hl;
            r.sp = 0xDFF0;
            r.pc = 0x2B7B;
            mul(r, machine);

            const std::uint16_t want = static_cast<std::uint16_t>(hl * a);
            if (r.hl == want) ++product_ok;
            else std::println("      {:04x} * {:02x} = {:04x}, native said {:04x}", hl, a, want, r.hl);

            check(r.de == hl, "DE is left holding the ORIGINAL HL");
            check(static_cast<std::uint8_t>(r.bc >> 8) == 0, "B counts down to zero");
            check(static_cast<std::uint8_t>(r.bc & 0xFF) == 0xEF, "C is untouched");
            check(static_cast<std::uint8_t>(r.af >> 8) == a,
                  "A comes back round to its starting value after eight rotations");
            check((r.af & 0x0F) == 0, "the low nibble of F does not exist");
            check(r.sp == 0xDFF0 && r.pc == 0x2B7B,
                  "the body leaves PC and SP alone — returning is not its job");

            // The flags the loop's LAST instruction leaves: `dec B` with B reaching zero.
            check((r.af & 0x80) != 0, "Z is set: the loop counter reached zero");
            check((r.af & 0x40) != 0, "N is set: the last operation was a subtraction");
            check((r.af & 0x20) == 0, "H is clear: 1 - 1 borrows nothing out of bit 4");

            // Carry survives `dec B`, so it is whatever the last arithmetic in the eighth pass
            // left. The eighth `rlca` examines bit 0 of the original A: if that bit is clear the
            // accumulate is skipped and rlca itself cleared the carry; if it is set, the carry is
            // the one out of the final 16-bit add. Derived here from the instruction sequence
            // rather than copied from the body.
            bool want_c = false;
            if (a & 0x01) {
                // The accumulator just before the eighth add is (hl * (a >> 1)) shifted once more.
                const std::uint16_t acc =
                    static_cast<std::uint16_t>(static_cast<std::uint16_t>(hl * (a >> 1)) << 1);
                want_c = (static_cast<std::uint32_t>(acc) + hl) > 0xFFFF;
            }
            check(((r.af & 0x10) != 0) == want_c, "C is the carry the eighth pass left behind");
        }
    }
    check(product_ok == cases,
          std::format("the product is right in all {} case(s) — {} were", cases, product_ok));

    // An unknown routine must be REFUSED by name. Silently accepting it would let a typo in
    // --override read as an override that is on and doing nothing.
    ffa::hooks::Overrides ov;
    std::string err;
    check(!ov.set_mode("NoSuchRoutine", ffa::hooks::Mode::kOn, err),
          "an unknown override name is refused");
    check(err.find("NoSuchRoutine") != std::string::npos, "and the error names it");

    ffa::hooks::Mode m = ffa::hooks::Mode::kOff;
    check(ffa::hooks::parse_mode("verify", m) && m == ffa::hooks::Mode::kVerify, "a mode parses");
    check(!ffa::hooks::parse_mode("yes", m), "an unknown mode is refused, not defaulted to on");

    std::println("{} checks, {} failure(s)", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
