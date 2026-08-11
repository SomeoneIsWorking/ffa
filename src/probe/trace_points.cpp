#include "probe/trace_points.h"

#include "gb/symbols.h"
#include "lucent/log.h"

#include <charconv>
#include <format>

namespace ffa::probe {
namespace {

bool parse_hex(std::string_view text, std::uint16_t& out) {
    if (!text.empty() && (text.front() == '$' || text.front() == '#')) text.remove_prefix(1);
    else if (text.size() > 2 && text[0] == '0' && (text[1] == 'x' || text[1] == 'X'))
        text.remove_prefix(2);
    else
        return false;   // a bare word is a SYMBOL, not an address; guessing would mask a typo
    if (text.empty()) return false;
    unsigned value = 0;
    const auto* end = text.data() + text.size();
    const auto res = std::from_chars(text.data(), end, value, 16);
    if (res.ec != std::errc{} || res.ptr != end || value > 0xFFFF) return false;
    out = static_cast<std::uint16_t>(value);
    return true;
}

}  // namespace

bool TracePoints::bind(const std::vector<std::string>& specs, const gb::SymbolTable& syms,
                       std::string& error) {
    points_.clear();
    for (const auto& spec : specs) {
        State st;
        st.pt.label = spec;
        std::uint16_t addr = 0;
        if (parse_hex(spec, addr)) {
            st.pt.addr = addr;
        } else if (const auto found = syms.address_of(spec)) {
            st.pt.addr = *found;
        } else {
            error = std::format(
                "--trace: '{}' is neither a symbol in the {}-symbol table nor a $hex address. "
                "Refusing rather than binding nothing: a trace point on no address reports "
                "'never hit', which reads as a finding about the game instead of a typo.",
                spec, syms.size());
            return false;
        }
        points_.push_back(st);
    }
    return true;
}

void TracePoints::install(gb::Machine& machine) {
    if (points_.empty()) return;
    machine.on_execute([this, &machine](std::uint16_t pc, std::uint8_t opcode) {
        for (auto& st : points_) {
            if (st.pt.addr != pc) continue;
            ++st.pt.hits;
            const auto r = machine.registers();
            // Novelty, not a flat cap: print the first `limit_`, and after that only when the
            // registers differ from the last line printed. A run that hits a point ten thousand
            // times with one distinct state should print one line, and a run that hits it twice
            // with two different states must print both.
            const bool novel = !st.have_last || !(r == st.last);
            if (st.printed < limit_ || novel) {
                lucent::info("trace",
                             "{} @${:04x} #{}  AF=${:04x} BC=${:04x} DE=${:04x} HL=${:04x} "
                             "SP=${:04x}  (B={:3} C={:3} D={:3} E={:3}) op=${:02x}",
                             st.pt.label, pc, st.pt.hits, r.af, r.bc, r.de, r.hl, r.sp,
                             r.bc >> 8, r.bc & 0xFF, r.de >> 8, r.de & 0xFF, opcode);
                ++st.printed;
            }
            st.last = r;
            st.have_last = true;
        }
        return false;   // never handled: this observes, it does not replace
    });
}

void TracePoints::report() const {
    if (points_.empty()) return;
    for (const auto& st : points_) {
        if (st.pt.hits == 0) {
            // A point that never fired is the most misreadable result this tool can produce, so it
            // is an explicit line rather than an absence.
            lucent::warn("trace",
                         "{} @${:04x}: NEVER REACHED in this run — this says nothing about the "
                         "address being wrong or right, only that the replay did not get there",
                         st.pt.label, st.pt.addr);
        } else {
            lucent::info("trace", "{} @${:04x}: {} hit(s), {} line(s) shown", st.pt.label,
                         st.pt.addr, st.pt.hits, st.printed);
        }
    }
}

}  // namespace ffa::probe
