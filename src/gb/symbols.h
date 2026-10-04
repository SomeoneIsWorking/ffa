// The symbol table produced by reassembling the disassembly (`rom.sym`, rgbds format).
//
// This is what makes the port possible without reimplementing the game: every routine to hook and
// every piece of world state to read is named, and its (bank, address) is exact — proven exact,
// because scripts/build-rom.sh shows the same source reassembles to the player's ROM byte for byte.
//
// Lines look like `01:4000 runMainInputHandler`. WRAM symbols appear in bank 00 with an address at
// or above $C000.
#pragma once

#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace ffa::gb {

struct Symbol {
    std::string name;
    std::uint8_t bank  = 0;
    std::uint16_t addr = 0;

    bool is_wram() const { return addr >= 0xC000 && addr < 0xE000; }
    bool is_hram() const { return addr >= 0xFF80; }
    bool is_rom() const { return addr < 0x8000; }
};

class SymbolTable {
  public:
    // Returns false and fills `error` if the file is missing or contains no usable symbols. It never
    // returns an empty table as success: "0 symbols" and "never loaded" must not look alike.
    bool load(const std::filesystem::path& sym_file, std::string& error);

    // Exact lookup by name.
    const Symbol* find(std::string_view name) const;

    // Address of a named symbol, or nullopt. Callers that cannot proceed without it should say so
    // loudly rather than substituting a plausible constant.
    std::optional<std::uint16_t> address_of(std::string_view name) const;

    std::size_t size() const { return symbols_.size(); }
    std::size_t wram_count() const { return wram_count_; }
    const std::vector<Symbol>& all() const { return symbols_; }
    const std::filesystem::path& source() const { return source_; }

  private:
    std::vector<Symbol> symbols_;
    std::unordered_map<std::string, std::size_t> by_name_;
    std::size_t wram_count_ = 0;
    std::filesystem::path source_;
};

} // namespace ffa::gb
