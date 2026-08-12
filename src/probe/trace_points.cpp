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
        std::string_view body(spec);
        if (const auto colon = body.find(':'); colon != std::string_view::npos) {
            // The bank half is bare hex — `13:$4009`, the way the disassembly and the trace
            // output both write it. parse_hex demands a $ because a bare word there would be a
            // symbol; here there is no such ambiguity, so the sigil is optional.
            std::uint16_t bank = 0;
            std::string_view bank_text = body.substr(0, colon);
            if (!bank_text.empty() && bank_text.front() == '$') bank_text.remove_prefix(1);
            const auto* bend = bank_text.data() + bank_text.size();
            unsigned bval = 0;
            const auto bres = std::from_chars(bank_text.data(), bend, bval, 16);
            if (bank_text.empty() || bres.ec != std::errc{} || bres.ptr != bend || bval > 0x1FF) {
                error = std::format("--trace: '{}' looks bank-qualified but '{}' is not a hex "
                                    "bank number", spec, body.substr(0, colon));
                return false;
            }
            bank = static_cast<std::uint16_t>(bval);
            st.pt.bank = static_cast<int>(bank);
            body = body.substr(colon + 1);
        }
        if (parse_hex(body, addr)) {
            st.pt.addr = addr;
        } else if (const auto found = syms.address_of(std::string(body))) {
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
            const auto r = machine.registers();
            // Novelty on the WRITER, not a flat cap: print the first `limit_` changes, and after
            // that any change made from a bank:PC not seen before. A single uploader hammering the
            // address stays at `limit_` lines; a rare second writer — the whole reason to run a
            // watch — always prints.
            const std::uint32_t who =
                (static_cast<std::uint32_t>(bank_of(machine, r.pc)) << 16) | r.pc;
            const bool new_writer = !w.writers.contains(who);
            ++w.writers[who];
            if (w.printed < limit_ || new_writer) {
                // PC has already advanced past the storing instruction, so the write came from
                // shortly BEFORE this address — enough to find it in the listing.
                lucent::info("watch",
                             "{} @${:04x}: ${:02x} -> ${:02x}  by {:02x}:${:04x}  "
                             "map ${:02x} room ({},{})  romb ${:02x}  "
                             "AF=${:04x} BC=${:04x} DE=${:04x} HL=${:04x}",
                             w.label, addr, w.have_last ? w.last : 0, value,
                             bank_of(machine, r.pc), r.pc,
                             // WHICH ROOM WAS LOADING. Without this, a write caught during a room
                             // load can only be attributed by guessing from the source address,
                             // and I did exactly that on issue #47 — inferred the room from DE
                             // falling inside its computed stream range, with no way to check.
                             // wMapNumber/wRoomX/wRoomY are fixed WRAM addresses (bank00:$26dc
                             // and $273b/$273f write them), so this costs three peeks.
                             machine.peek(0xC3F5), machine.peek(0xC3F6), machine.peek(0xC3F7),
                             // THE MAPPED ROM BANK. A register pointing into $4000-$7FFF names a
                             // different byte in every bank, so a line without this cannot be read
                             // as "the data it was looking at" — on issue #47 I ended up searching
                             // all sixteen banks by hand for a value the instrument could have
                             // named. Same class of gap as the room field beside it.
                             machine.rom_bank(),
                             r.af, r.bc, r.de, r.hl);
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
            if (st.pt.bank >= 0 && bank_of(machine, pc) != st.pt.bank) {
                ++st.pt.hits_other_bank;
                continue;
            }
            ++st.pt.hits;
            const auto r = machine.registers();
            // Novelty, not a flat cap: print the first `limit_`, and after that only when the
            // registers differ from the last line printed. A run that hits a point ten thousand
            // times with one distinct state should print one line, and a run that hits it twice
            // with two different states must print both.
            const bool novel = !st.have_last || !(r == st.last);
            if (st.printed < limit_ || novel) {
                lucent::info("trace",
                             "{} @{:02x}:${:04x} #{}  romb ${:02x}  AF=${:04x} BC=${:04x} "
                             "DE=${:04x} "
                             "HL=${:04x} SP=${:04x}  (B={:3} C={:3} D={:3} E={:3}) op=${:02x}",
                             // THE MAPPED BANK, same reason as --watch. A register holding a
                             // $4000-$7fff pointer names a different byte in every bank, and the
                             // PC's bank (printed above) is NOT necessarily the data's — bank 00
                             // code reads banked data constantly. Omitting it cost issue #47 six
                             // wrong hypotheses: the answer was "bank $18", a bank the base ROM
                             // does not even have.
                             st.pt.label, bank_of(machine, pc), pc, st.pt.hits,
                             machine.rom_bank(), r.af, r.bc, r.de,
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
            lucent::info("watch", "{} @${:04x}: {} write(s), {} value change(s), {} shown, "
                                  "{} distinct writer(s)",
                         w.label, w.addr, w.writes, w.changes, w.printed, w.writers.size());
            // EVERY writer, with its count. The per-change lines are capped; this is not, because
            // "which code touches this byte" is the question and a partial answer to it reads as a
            // complete one. Sorted by count so the hammering uploader and the one rare caller are
            // both visible and told apart.
            std::vector<std::pair<std::uint32_t, std::uint64_t>> by_count(w.writers.begin(),
                                                                          w.writers.end());
            std::sort(by_count.begin(), by_count.end(),
                      [](const auto& a, const auto& b) { return a.second > b.second; });
            lucent::Line line;
            line.add("{} writers: ", w.label);
            for (const auto& [who, n] : by_count) {
                line.add("{:02x}:${:04x} x{}  ", who >> 16, who & 0xFFFF, n);
            }
            line.flush(lucent::Level::Info, "watch");
        }
    }
    if (points_.empty()) return;
    for (const auto& st : points_) {
        if (st.pt.hits == 0) {
            // A point that never fired is the most misreadable result this tool can produce, so it
            // is an explicit line rather than an absence.
            if (st.pt.hits_other_bank > 0) {
                // The difference between "the code never ran" and "the code never ran IN THAT
                // BANK, but the address was reached this many times elsewhere" is the whole
                // reason bank qualification exists. Saying only the first would send the reader
                // looking for a wrong address.
                lucent::warn("trace",
                             "{} @${:04x}: never reached IN BANK ${:02x} — but the address was "
                             "executed {} time(s) in other banks, so the address is live and the "
                             "BANK is what did not come up",
                             st.pt.label, st.pt.addr, st.pt.bank, st.pt.hits_other_bank);
            } else {
                lucent::warn("trace",
                             "{} @${:04x}: NEVER REACHED in this run — this says nothing about "
                             "the address being wrong or right, only that the replay did not get "
                             "there",
                             st.pt.label, st.pt.addr);
            }
        } else {
            lucent::info("trace", "{} @${:04x}: {} hit(s){}, {} line(s) shown", st.pt.label,
                         st.pt.addr, st.pt.hits,
                         st.pt.hits_other_bank > 0
                             ? std::format(" (+{} in other banks, excluded)", st.pt.hits_other_bank)
                             : std::string{},
                         st.printed);
        }
    }
}

}  // namespace ffa::probe
