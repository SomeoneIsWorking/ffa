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

bool TracePoints::watch(const std::vector<std::string>& specs, const gb::SymbolTable& syms,
                        std::string& error) {
    watches_.clear();
    for (const auto& spec : specs) {
        Watch w;
        w.label = spec;
        std::uint16_t addr = 0;
        if (parse_hex(spec, addr)) {
            w.addr = addr;
        } else if (const auto found = syms.address_of(spec)) {
            w.addr = *found;
        } else {
            error = std::format(
                "--watch: '{}' is neither a symbol in the {}-symbol table nor a $hex address. "
                "Refusing rather than watching nothing, which would report 'never written'.",
                spec, syms.size());
            return false;
        }
        watches_.push_back(w);
    }
    return true;
}

namespace {
// bank:PC, the way the disassembly writes an address. A PC below $4000 is always bank 0; above it
// the mapped bank is the other half of the address and a line without it names 64 places at once
// in the DX image.
std::uint16_t bank_of(const gb::Machine& machine, std::uint16_t pc) {
    return pc < 0x4000 ? 0 : machine.rom_bank();
}
}  // namespace

void TracePoints::install_watch(gb::Machine& machine) {
    if (watches_.empty()) return;
    machine.on_write([this, &machine](std::uint16_t addr, std::uint8_t value) {
        for (auto& w : watches_) {
            if (w.addr != addr) continue;
            ++w.writes;
            if (w.have_last && w.last == value) continue;   // rewriting the same byte is noise
            ++w.changes;
            if (w.printed < limit_) {
                const auto r = machine.registers();
                // PC has already advanced past the storing instruction, so the write came from
                // shortly BEFORE this address — enough to find it in the listing.
                lucent::info("watch",
                             "{} @${:04x}: ${:02x} -> ${:02x}  by {:02x}:${:04x}  "
                             "AF=${:04x} BC=${:04x} DE=${:04x} HL=${:04x}",
                             w.label, addr, w.have_last ? w.last : 0, value,
                             bank_of(machine, r.pc), r.pc, r.af, r.bc, r.de, r.hl);
                ++w.printed;
            }
            w.last = value;
            w.have_last = true;
        }
    });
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
                             "{} @{:02x}:${:04x} #{}  AF=${:04x} BC=${:04x} DE=${:04x} "
                             "HL=${:04x} SP=${:04x}  (B={:3} C={:3} D={:3} E={:3}) op=${:02x}",
                             st.pt.label, bank_of(machine, pc), pc, st.pt.hits, r.af, r.bc, r.de,
                             r.hl, r.sp,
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
    for (const auto& w : watches_) {
        if (w.writes == 0) {
            lucent::warn("watch",
                         "{} @${:04x}: NEVER WRITTEN in this run — which is a fact about the run, "
                         "not about the address",
                         w.label, w.addr);
        } else {
            lucent::info("watch", "{} @${:04x}: {} write(s), {} value change(s), {} shown",
                         w.label, w.addr, w.writes, w.changes, w.printed);
        }
    }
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
