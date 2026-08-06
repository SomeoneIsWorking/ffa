#include "core/rom_source.h"

#include <cstdlib>
#include <fstream>
#include <format>

#include "core/ips.h"
#include "core/sha1.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace ffa {
namespace {

namespace fs = std::filesystem;

// Drop-in names accepted in the project directory, in order.
constexpr const char* kRomDropIns[] = {"rom.gb", "ffa.gb", "Final Fantasy Adventure (USA).gb"};
constexpr const char* kIpsDropIns[] = {"ffa-dx.ips", "dx.ips",
                                       "Final Fantasy Adventure DX (USA).ips"};

std::optional<std::vector<std::uint8_t>> read_file(const fs::path& p) {
    std::ifstream in(p, std::ios::binary);
    if (!in) return std::nullopt;
    return std::vector<std::uint8_t>((std::istreambuf_iterator<char>(in)),
                                     std::istreambuf_iterator<char>());
}

std::string trim(std::string_view s) {
    const auto b = s.find_first_not_of(" \t\r\n");
    if (b == std::string_view::npos) return {};
    const auto e = s.find_last_not_of(" \t\r\n");
    return std::string(s.substr(b, e - b + 1));
}

// Tries one candidate path. Appends exactly one SearchStep describing what happened, so the caller's
// failure message enumerates every location without the callee deciding what is interesting.
std::optional<LoadedImage> try_load(const fs::path& path, std::string origin,
                                    const KnownImage& expect, std::vector<SearchStep>& log) {
    if (path.empty()) {
        log.push_back({std::move(origin), path, "not set"});
        return std::nullopt;
    }
    auto bytes = read_file(path);
    if (!bytes) {
        log.push_back({std::move(origin), path, "missing or unreadable"});
        return std::nullopt;
    }
    const std::string got = to_hex(sha1(*bytes));
    if (got != expect.sha1) {
        log.push_back({std::move(origin), path,
                       std::format("wrong content: sha1 {} ({} bytes), expected {}", got,
                                   bytes->size(), expect.sha1)});
        return std::nullopt;
    }
    log.push_back({std::move(origin), path, "ok"});
    return LoadedImage{path, std::move(*bytes), got};
}

// Env, then each drop-in. `explicit_path`, when set, is the only candidate.
std::optional<LoadedImage> find_image(const fs::path& project_dir, const fs::path& explicit_path,
                                      const char* env_key, const char* const* drop_ins,
                                      std::size_t drop_in_count, const KnownImage& expect,
                                      const char* cli_flag, std::vector<SearchStep>& log) {
    if (!explicit_path.empty()) return try_load(explicit_path, cli_flag, expect, log);

    const std::string from_env = lucent::config::text(env_key);
    if (!from_env.empty()) {
        if (auto img = try_load(from_env, std::format("env FFA_{}", env_key), expect, log))
            return img;
    } else {
        log.push_back({std::format("env FFA_{}", env_key), {}, "not set"});
    }

    for (std::size_t i = 0; i < drop_in_count; ++i) {
        const fs::path p = project_dir / drop_ins[i];
        if (!fs::exists(p)) continue;  // absent drop-ins are the normal case; do not spam the log
        if (auto img = try_load(p, "drop-in", expect, log)) return img;
    }
    log.push_back({"drop-in", project_dir, std::format("no matching file (looked for {})",
                                                       [&] {
                                                           std::string s;
                                                           for (std::size_t i = 0; i < drop_in_count; ++i) {
                                                               if (i) s += ", ";
                                                               s += drop_ins[i];
                                                           }
                                                           return s;
                                                       }())});
    return std::nullopt;
}

}  // namespace

std::size_t load_dotenv(const fs::path& env_file) {
    std::ifstream in(env_file);
    if (!in) return 0;
    std::size_t set = 0;
    std::string line;
    while (std::getline(in, line)) {
        const std::string t = trim(line);
        if (t.empty() || t[0] == '#') continue;
        const auto eq = t.find('=');
        if (eq == std::string::npos) {
            lucent::warn("boot", "{}: ignoring line without '=': {}", env_file.string(), t);
            continue;
        }
        const std::string key = trim(t.substr(0, eq));
        std::string value = trim(t.substr(eq + 1));
        if (value.size() >= 2 && (value.front() == '"' || value.front() == '\'') &&
            value.back() == value.front()) {
            value = value.substr(1, value.size() - 2);
        }
        if (key.empty()) continue;
        if (::setenv(key.c_str(), value.c_str(), /*overwrite=*/0) == 0) ++set;
    }
    lucent::debug("boot", "{}: set {} key(s)", env_file.string(), set);
    return set;
}

RomLoadResult load_roms(const fs::path& project_dir, const fs::path& explicit_rom,
                        const fs::path& explicit_ips) {
    RomLoadResult result;

    auto base = find_image(project_dir, explicit_rom, "ROM", kRomDropIns, std::size(kRomDropIns),
                           kBaseRom, "--rom", result.searched);
    if (!base) {
        result.error = std::format(
            "no usable copy of \"{}\" (sha1 {}) was found; searched {} location(s)", kBaseRom.name,
            kBaseRom.sha1, result.searched.size());
        return result;
    }

    RomSet roms;
    roms.base = std::move(*base);

    // The DX patch is optional. Absence is reported, never treated as a silent success.
    auto ips = find_image(project_dir, explicit_ips, "DX_IPS", kIpsDropIns, std::size(kIpsDropIns),
                          kDxPatch, "--dx-ips", result.searched);
    if (ips) {
        const IpsResult patched = apply_ips(roms.base.data, ips->data);
        if (!patched.ok) {
            result.error = std::format("DX patch {} failed to apply: {}", ips->path.string(),
                                       patched.error);
            return result;
        }
        const std::string got = to_hex(sha1(patched.data));
        if (got != kDxRom.sha1) {
            result.error =
                std::format("DX patch applied ({} records, {} bytes) but produced sha1 {}, expected {}",
                            patched.records, patched.bytes, got, kDxRom.sha1);
            return result;
        }
        lucent::info("boot", "DX colour patch applied: {} records, {} bytes, image {} -> {} KiB",
                     patched.records, patched.bytes, roms.base.data.size() / 1024,
                     patched.data.size() / 1024);
        roms.dx = LoadedImage{ips->path, patched.data, got};
    } else {
        lucent::info("boot",
                     "no DX colour patch supplied — colour data will be unavailable "
                     "(set FFA_DX_IPS or drop {} into {})",
                     kIpsDropIns[0], project_dir.string());
    }

    result.ok = true;
    result.roms = std::move(roms);
    return result;
}

}  // namespace ffa
