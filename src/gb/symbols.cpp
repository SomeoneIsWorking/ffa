#include "gb/symbols.h"

#include <charconv>
#include <fstream>
#include <format>

#include "lucent/log.h"

namespace ffa::gb {
namespace {

// Parses `BB:AAAA name`. Returns false for comments, blanks and anything malformed — and malformed
// lines are COUNTED by the caller rather than skipped quietly, because a format change that silently
// dropped every line would otherwise present as a working table with nothing in it.
bool parse_line(std::string_view line, Symbol& out) {
    while (!line.empty() && (line.front() == ' ' || line.front() == '\t')) line.remove_prefix(1);
    if (line.empty() || line.front() == ';') return false;

    const auto colon = line.find(':');
    if (colon == std::string_view::npos || colon == 0) return false;
    const auto space = line.find_first_of(" \t", colon);
    if (space == std::string_view::npos) return false;

    unsigned bank = 0, addr = 0;
    const auto bank_sv = line.substr(0, colon);
    const auto addr_sv = line.substr(colon + 1, space - colon - 1);
    if (std::from_chars(bank_sv.data(), bank_sv.data() + bank_sv.size(), bank, 16).ec != std::errc{})
        return false;
    if (std::from_chars(addr_sv.data(), addr_sv.data() + addr_sv.size(), addr, 16).ec != std::errc{})
        return false;
    if (addr > 0xFFFF || bank > 0xFF) return false;

    auto name = line.substr(space + 1);
    while (!name.empty() && (name.front() == ' ' || name.front() == '\t')) name.remove_prefix(1);
    while (!name.empty() && (name.back() == '\r' || name.back() == ' ')) name.remove_suffix(1);
    if (name.empty()) return false;

    out.name = std::string(name);
    out.bank = static_cast<std::uint8_t>(bank);
    out.addr = static_cast<std::uint16_t>(addr);
    return true;
}

}  // namespace

bool SymbolTable::load(const std::filesystem::path& sym_file, std::string& error) {
    std::ifstream in(sym_file);
    if (!in) {
        error = std::format(
            "cannot read {} — run ./scripts/build-rom.sh to reassemble the disassembly and produce it",
            sym_file.string());
        return false;
    }

    symbols_.clear();
    by_name_.clear();
    wram_count_ = 0;

    std::size_t lines = 0, rejected = 0;
    std::string line;
    Symbol sym;
    while (std::getline(in, line)) {
        ++lines;
        if (line.empty() || line[0] == ';') continue;
        if (!parse_line(line, sym)) {
            ++rejected;
            continue;
        }
        if (sym.is_wram()) ++wram_count_;
        by_name_.emplace(sym.name, symbols_.size());
        symbols_.push_back(sym);
    }

    if (symbols_.empty()) {
        error = std::format("{}: {} line(s) read, none parsed as a symbol", sym_file.string(), lines);
        return false;
    }
    // A handful of rejects is normal (the rgblink banner). A large fraction means the format moved,
    // which must be visible rather than showing up later as one mysteriously missing symbol.
    if (rejected > symbols_.size() / 20) {
        lucent::warn("symbols", "{}: {} of {} lines did not parse — is the .sym format as expected?",
                     sym_file.string(), rejected, lines);
    }

    source_ = sym_file;
    lucent::info("symbols", "{}: {} symbols ({} in WRAM), {} line(s) rejected",
                 sym_file.filename().string(), symbols_.size(), wram_count_, rejected);
    return true;
}

const Symbol* SymbolTable::find(std::string_view name) const {
    const auto it = by_name_.find(std::string(name));
    return it == by_name_.end() ? nullptr : &symbols_[it->second];
}

std::optional<std::uint16_t> SymbolTable::address_of(std::string_view name) const {
    if (const Symbol* s = find(name)) return s->addr;
    return std::nullopt;
}

}  // namespace ffa::gb
