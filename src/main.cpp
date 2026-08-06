// ffa — Final Fantasy Adventure, HD-2D.
//
// Milestone 1: the player's real ROM boots and runs on the embedded core, its symbol table is
// resolved, and live world state can be read out of guest RAM by name.

#include <SDL3/SDL.h>

#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <format>
#include <print>
#include <set>
#include <string_view>

#include "core/png.h"
#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace fs = std::filesystem;

namespace {

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path dx_ips;
    fs::path screenshot;
    int frames = 0;
    bool headless = false;
    bool autopilot = false;
    bool selftest = false;
    bool help = false;
};

void print_usage() {
    std::println(R"(ffa — Final Fantasy Adventure, HD-2D

usage: ffa [options]

  --rom <path>          base ROM (otherwise FFA_ROM, or a drop-in in the project dir)
  --dx-ips <path>       DX colour patch (otherwise FFA_DX_IPS, or a drop-in)
  --project-dir <path>  where drop-in files and .env are looked for (default: cwd)
  --headless            run without a window
  --autopilot           drive a scripted sequence to the name-entry screen (implies --headless)
  --frames <n>          run this many frames, then exit
  --screenshot <path>   write the reference picture as a PNG after the run
  --selftest            run the built-in self-checks and exit
  -h, --help            this message

diagnostics:
  FFA_LUCENT_DEBUG=boot,gb,symbols,extract,render   (or 'all')
  FFA_LUCENT_LOG_FILE=<path>

This program ships no game content. Supply your own legally obtained files.)");
}

void report_search(const ffa::RomLoadResult& r) {
    for (const auto& step : r.searched) {
        const std::string where = step.path.empty() ? std::string("-") : step.path.string();
        lucent::info("boot", "  {:<16} {}  [{}]", step.origin, where, step.outcome);
    }
}

bool parse_args(int argc, char** argv, Options& o) {
    for (int i = 1; i < argc; ++i) {
        const std::string_view a = argv[i];
        auto next = [&](const char* what) -> const char* {
            if (i + 1 >= argc) {
                lucent::error("boot", "{} requires an argument", what);
                return nullptr;
            }
            return argv[++i];
        };
        if (a == "--rom") { const char* v = next("--rom"); if (!v) return false; o.rom = v; }
        else if (a == "--dx-ips") { const char* v = next("--dx-ips"); if (!v) return false; o.dx_ips = v; }
        else if (a == "--project-dir") { const char* v = next("--project-dir"); if (!v) return false; o.project_dir = v; }
        else if (a == "--screenshot") { const char* v = next("--screenshot"); if (!v) return false; o.screenshot = v; }
        else if (a == "--frames") { const char* v = next("--frames"); if (!v) return false; o.frames = std::atoi(v); }
        else if (a == "--headless") { o.headless = true; }
        else if (a == "--autopilot") { o.autopilot = true; o.headless = true; }
        else if (a == "--selftest") { o.selftest = true; }
        else if (a == "-h" || a == "--help") { o.help = true; }
        else {
            lucent::error("boot", "unknown option: {}", a);
            return false;
        }
    }
    return true;
}

int run_selftest(const Options& o) {
    int checks = 0, failures = 0;
    auto check = [&](bool cond, std::string_view what) {
        ++checks;
        if (cond) lucent::info("selftest", "PASS  {}", what);
        else { lucent::error("selftest", "FAIL  {}", what); ++failures; }
    };

    const auto missing = ffa::load_roms(o.project_dir, "/nonexistent/definitely-not-a-rom.gb");
    check(!missing.ok, "an explicit missing ROM path fails");
    check(!missing.searched.empty(), "a failed search still reports the locations it tried");

    ffa::gb::SymbolTable syms;
    std::string err;
    check(!syms.load("/nonexistent/rom.sym", err), "a missing symbol file fails");
    check(!err.empty(), "the symbol failure explains how to produce the file");

    lucent::info("selftest", "{} check(s) run, {} failed", checks, failures);
    return failures == 0 ? 0 : 1;
}

// Reports the picture in a way that distinguishes "drew a frame" from "drew nothing". A screenshot
// that is a single flat colour is the classic broken-instrument signature, so the colour count is
// always printed rather than only on failure.
void report_picture(std::span<const std::uint32_t> fb) {
    std::set<std::uint32_t> colours(fb.begin(), fb.end());
    lucent::info("gb", "picture: {}x{}, {} distinct colour(s){}", ffa::gb::kScreenW,
                 ffa::gb::kScreenH, colours.size(),
                 colours.size() <= 1 ? "  <-- FLAT: the machine drew nothing" : "");
}

// A handful of symbols whose live values say plainly whether the game is actually running, rather
// than merely not crashing.
void report_state(const ffa::gb::Machine& m, const ffa::gb::SymbolTable& syms) {
    static constexpr const char* kWatch[] = {"wMainGameState", "wMainGameStateFlags", "wMapNumber",
                                             "wRoomX", "wRoomY", "wVideoLCDC", "wVideoSCX",
                                             "wVideoSCY"};
    for (const char* name : kWatch) {
        const auto* sym = syms.find(name);
        if (!sym) {
            lucent::warn("gb", "  {:<22} NOT IN SYMBOL TABLE", name);
            continue;
        }
        lucent::info("gb", "  {:<22} ${:04x} = ${:02x}", name, sym->addr, m.peek(sym->addr));
    }
}

// A scripted input sequence, so "does the game actually play?" is answerable without a human at the
// controls.
//
// SCOPE, honestly: this drives title -> New Game -> the opening story sequence, and no further. It
// does not reach the overworld. Getting there means clearing name entry, which requires knowing
// which screen is up — a frame-timed script cannot, and mashing START there alternately ends and
// re-enters it. The fix is to drive input from the game's own state (docs/re-frontier.md, step
// `state-view`), not to hunt for frame numbers that happen to work; those rot the moment timing
// changes, and rot silently.
struct ScriptedPress {
    int frame_down;
    int frame_up;
    ffa::gb::Button button;
};

constexpr ScriptedPress kNewGameScript[] = {
    {240, 250, ffa::gb::Button::kStart},   // skip the title
    {320, 330, ffa::gb::Button::kA},       // confirm "New Game"
};

constexpr int kAutopilotReaches = 400;  // frames after which the script has nothing left to do

void apply_autopilot(ffa::gb::Machine& m, bool enabled, int frame) {
    if (!enabled) return;
    for (const auto& p : kNewGameScript) {
        if (frame == p.frame_down) m.set_button(p.button, true);
        if (frame == p.frame_up) m.set_button(p.button, false);
    }
    if (frame == kAutopilotReaches) {
        lucent::info("gb",
                     "autopilot script exhausted at frame {} — the game is in the opening "
                     "sequence; reaching the overworld needs the state view",
                     frame);
    }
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

    // The symbol table is what makes this a port rather than an emulator front-end. Its absence is
    // not fatal yet, but it is reported as the real limitation it is.
    ffa::gb::SymbolTable syms;
    std::string err;
    const fs::path sym_path = opts.project_dir / "third_party/FFA-Disassembly/rom.sym";
    const bool have_syms = syms.load(sym_path, err);
    if (!have_syms) lucent::warn("symbols", "{}", err);

    ffa::gb::Machine machine;
    if (!machine.load(roms.base.data, err)) {
        lucent::error("gb", "{}", err);
        return 1;
    }

    const int frames = opts.frames > 0 ? opts.frames : (opts.headless ? 600 : 0);
    if (frames > 0) {
        for (int i = 0; i < frames; ++i) {
            apply_autopilot(machine, opts.autopilot, i);
            machine.run_frame();
        }
        lucent::info("gb", "ran {} frame(s)", machine.frames());
        report_picture(machine.framebuffer());
        if (have_syms) report_state(machine, syms);
    }

    if (!opts.screenshot.empty()) {
        if (!ffa::write_png(opts.screenshot, machine.framebuffer(), ffa::gb::kScreenW,
                            ffa::gb::kScreenH, err)) {
            lucent::error("gb", "screenshot: {}", err);
            return 1;
        }
        lucent::info("gb", "screenshot written to {}", opts.screenshot.string());
    }

    if (!opts.headless) {
        if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD)) {
            lucent::error("boot", "SDL_Init failed: {}", SDL_GetError());
            return 1;
        }
        const int v = SDL_GetVersion();
        lucent::info("boot", "SDL {}.{}.{}, video driver '{}'", SDL_VERSIONNUM_MAJOR(v),
                     SDL_VERSIONNUM_MINOR(v), SDL_VERSIONNUM_MICRO(v),
                     SDL_GetCurrentVideoDriver() ? SDL_GetCurrentVideoDriver() : "none");
        SDL_Quit();
    }

    return 0;
}
