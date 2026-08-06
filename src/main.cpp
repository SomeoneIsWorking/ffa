// ffa — Final Fantasy Adventure, HD-2D.
//
// Milestone 0: prove the toolchain and provision game content. The player's ROM (and optionally the
// DX colour patch) are located, verified and reported; SDL3 is initialised and its version printed.
// Nothing is rendered yet.

#include <SDL3/SDL.h>

#include <cstdlib>
#include <filesystem>
#include <format>
#include <print>
#include <string_view>

#include "core/rom_source.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace fs = std::filesystem;

namespace {

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path dx_ips;
    bool selftest = false;
    bool help = false;
};

void print_usage() {
    std::println(R"(ffa — Final Fantasy Adventure, HD-2D

usage: ffa [options]

  --rom <path>          base ROM (otherwise FFA_ROM, or a drop-in in the project dir)
  --dx-ips <path>       DX colour patch (otherwise FFA_DX_IPS, or a drop-in)
  --project-dir <path>  where drop-in files and .env are looked for (default: cwd)
  --selftest            run the built-in self-checks and exit
  -h, --help            this message

diagnostics:
  FFA_LUCENT_DEBUG=boot,cpu,ppu,extract,render   (or 'all')
  FFA_LUCENT_LOG_FILE=<path>

This program ships no game content. Supply your own legally obtained files.)");
}

// Reports what the search actually did, on success as well as failure. A bare "not found" with no
// list of locations is indistinguishable from never having looked.
void report_search(const ffa::RomLoadResult& r) {
    for (const auto& step : r.searched) {
        const std::string where = step.path.empty() ? std::string("-") : step.path.string();
        if (step.outcome == "ok")
            lucent::info("boot", "  {:<16} {}  [ok]", step.origin, where);
        else
            lucent::info("boot", "  {:<16} {}  [{}]", step.origin, where, step.outcome);
    }
}

bool parse_args(int argc, char** argv, Options& o) {
    for (int i = 1; i < argc; ++i) {
        const std::string_view a = argv[i];
        auto next = [&](const char* what) -> const char* {
            if (i + 1 >= argc) {
                lucent::error("boot", "{} requires a path", what);
                return nullptr;
            }
            return argv[++i];
        };
        if (a == "--rom") { const char* v = next("--rom"); if (!v) return false; o.rom = v; }
        else if (a == "--dx-ips") { const char* v = next("--dx-ips"); if (!v) return false; o.dx_ips = v; }
        else if (a == "--project-dir") { const char* v = next("--project-dir"); if (!v) return false; o.project_dir = v; }
        else if (a == "--selftest") { o.selftest = true; }
        else if (a == "-h" || a == "--help") { o.help = true; }
        else {
            lucent::error("boot", "unknown option: {}", a);
            return false;
        }
    }
    return true;
}

// A self-test that must produce a POSITIVE, so a provisioning path that silently never fires is
// caught here rather than looking like a clean run.
int run_selftest(const Options& o) {
    int failures = 0;
    auto check = [&](bool cond, std::string_view what) {
        if (cond) {
            lucent::info("selftest", "PASS  {}", what);
        } else {
            lucent::error("selftest", "FAIL  {}", what);
            ++failures;
        }
    };

    // A path that cannot exist must be reported as searched-and-rejected, not silently skipped.
    const auto missing = ffa::load_roms(o.project_dir, "/nonexistent/definitely-not-a-rom.gb");
    check(!missing.ok, "an explicit missing ROM path fails");
    check(!missing.searched.empty(), "a failed search still reports the locations it tried");

    lucent::info("selftest", "{} check(s) run, {} failed", 2 + 0, failures);
    return failures == 0 ? 0 : 1;
}

}  // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");

    Options opts;
    if (!parse_args(argc, argv, opts)) return 2;
    if (opts.help) {
        print_usage();
        return 0;
    }

    ffa::load_dotenv(opts.project_dir / ".env");

    if (opts.selftest) return run_selftest(opts);

    lucent::info("boot", "ffa {} — project dir {}", "0.1.0", opts.project_dir.string());
    lucent::info("boot", "searching for game content:");

    const auto loaded = ffa::load_roms(opts.project_dir, opts.rom, opts.dx_ips);
    report_search(loaded);
    if (!loaded.ok) {
        lucent::error("boot", "{}", loaded.error);
        lucent::error("boot",
                      "supply it with --rom <path>, FFA_ROM=<path> in {}/.env, "
                      "or by dropping rom.gb into {}",
                      opts.project_dir.string(), opts.project_dir.string());
        return 1;
    }

    const ffa::RomSet& roms = *loaded.roms;
    lucent::info("boot", "base ROM  {} ({} KiB, sha1 {})", roms.base.path.filename().string(),
                 roms.base.data.size() / 1024, roms.base.sha1);
    if (roms.dx)
        lucent::info("boot", "DX image  {} KiB, sha1 {}", roms.dx->data.size() / 1024,
                     roms.dx->sha1);

    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD)) {
        lucent::error("boot", "SDL_Init failed: {}", SDL_GetError());
        return 1;
    }
    const int v = SDL_GetVersion();
    lucent::info("boot", "SDL {}.{}.{}, video driver '{}'", SDL_VERSIONNUM_MAJOR(v),
                 SDL_VERSIONNUM_MINOR(v), SDL_VERSIONNUM_MICRO(v),
                 SDL_GetCurrentVideoDriver() ? SDL_GetCurrentVideoDriver() : "none");
    SDL_Quit();

    lucent::info("boot", "milestone 0 complete: content provisioned, toolchain live");
    return 0;
}
