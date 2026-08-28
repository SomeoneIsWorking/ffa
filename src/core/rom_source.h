// ROM provisioning.
//
// This project ships NO game content. The player supplies two files:
//
//   * the base Final Fantasy Adventure (USA) ROM  — required
//   * the "FFA DX" IPS colour patch               — optional, supplies the GBC palettes
//
// Both are found either from the environment / a gitignored `.env`, or by dropping the file into the
// project directory. Both mechanisms are always supported; neither is preferred.
//
// Every failure path names EVERY location that was searched. "ROM not found" without that list is
// indistinguishable from "I never looked", which is the failure mode this file exists to avoid.
#pragma once

#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace ffa {

// A content identity we know about. Anything else is rejected rather than decoded with addresses
// that would silently be wrong for it.
struct KnownImage {
    const char* name;
    const char* sha1;
    std::size_t size;
};

inline constexpr KnownImage kBaseRom{"Final Fantasy Adventure (USA)", "8b93c55ee2660c60cf86dd70058f96ace98782c8",
                                     256u * 1024};
inline constexpr KnownImage kDxPatch{"Final Fantasy Adventure DX (USA) IPS", "ac7226022c61756468aaac6cf0921ede7a158f99",
                                     48696};
inline constexpr KnownImage kDxRom{"Final Fantasy Adventure DX (USA), patched",
                                   "1ef57a4e566ad2339ed0a66389f838752df9c071", 1024u * 1024};

struct LoadedImage {
    std::filesystem::path path;
    std::vector<std::uint8_t> data;
    std::string sha1;
};

struct RomSet {
    LoadedImage base;              // always present when RomSet is returned
    std::optional<LoadedImage> dx; // the patched DX image, when the IPS was supplied
};

// Where a search looked, and what it found there. Reported on both success and failure so a negative
// result always carries its denominator.
struct SearchStep {
    std::string origin; // "env FFA_ROM", "drop-in", "--rom"
    std::filesystem::path path;
    std::string outcome; // "not set", "missing", "wrong hash: <got>", "ok"
};

struct RomLoadResult {
    bool ok = false;
    std::string error;
    std::vector<SearchStep> searched;
    std::optional<RomSet> roms;
};

// `project_dir` is where drop-in files are looked for; `explicit_rom` / `explicit_ips` come from the
// command line and, when given, are the ONLY locations tried (an explicit path that is wrong must
// fail, not silently fall back to some other file).
RomLoadResult load_roms(const std::filesystem::path& project_dir, const std::filesystem::path& explicit_rom = {},
                        const std::filesystem::path& explicit_ips = {});

// Reads `KEY=value` lines into the process environment without overwriting variables that are
// already set. Missing file is not an error — `.env` is optional. Returns the number of keys set.
std::size_t load_dotenv(const std::filesystem::path& env_file);

} // namespace ffa
