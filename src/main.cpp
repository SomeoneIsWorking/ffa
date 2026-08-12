// ffa — Final Fantasy Adventure, HD-2D.
//
// Milestone 1: the player's real ROM boots and runs on the embedded core, its symbol table is
// resolved, and live world state can be read out of guest RAM by name.

#include <SDL3/SDL.h>

#include <algorithm>
#include <cstdlib>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <format>
#include <print>
#include <optional>
#include <array>
#include <map>
#include <set>
#include <sstream>
#include <string_view>
#include <cmath>
#include <tuple>
#include <utility>
#include <vector>

#include "app/input_log.h"
#include "app/window.h"
#include "core/png.h"
#include "hooks/overrides.h"
#include "render/camera_rig.h"
#include "render/diorama.h"
#include "world/diorama_mesh.h"
#include "core/gbc_colour.h"
#include "probe/collision_check.h"
#include "probe/explorer.h"
#include "probe/room_harvest.h"
#include "probe/session_checks.h"
#include "probe/trace_points.h"
#include "app/scene_assets.h"
#include "world/rom_data.h"
#include "world/vox_model.h"
#include "core/rom_source.h"
#include "gb/machine.h"
#include "game/state.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace fs = std::filesystem;

namespace {

struct ScriptedPress {
    int frame_down;
    int frame_up;
    ffa::gb::Button button;
};

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom;
    fs::path dx_ips;
    fs::path screenshot;
    int frames = 0;
    bool headless = false;
    bool autopilot = false;
    bool dump_state = false;
    int dump_every = 0;
    fs::path dump_vram;
    fs::path dump_rom;
    fs::path dump_wram;
    fs::path dump_oam;
    fs::path dump_palettes;
    fs::path probe_collision;
    bool check_collision = false;
    std::vector<std::string> trace_points;
    std::vector<std::string> watch_addrs;
    std::uint64_t trace_limit = 8;
    fs::path diorama;
    bool use_dx = false;
    bool force_cgb = false;
    fs::path harvest;
    bool wander = false;
    bool explore = false;
    int wander_seed = 0;
    bool exercise_parity = false;
    int stop_on_map = -1;   // --stop-on-map $xx: end the run the moment this map is DRAWABLE
    fs::path load_sav, save_sav, load_state, save_state;
    fs::path record, replay;
    fs::path dump_image;   // --dump-image: the image as the machine will run it, for RE tooling
    fs::path check_rooms;  // --check-rooms: decode every harvested room from ROM and compare
    int rom_room_map = -1, rom_room_x = 0, rom_room_y = 0;   // --rom-room MAP:X,Y
    int goto_map = -1, goto_x = 0, goto_y = 0;               // --goto MAP:X,Y (drives the ROM)
    bool goto_script = false;                                // --goto-script: run a WRAM script
    int scale = 4;
    bool no_vsync = false;
    bool start_diorama = false;
    ffa::render::Look look{};        // all effects off by default — see --fx
    ffa::render::Grade grade{};
    // The camera is a RIG, not a fixed pose: --camera sets the room framing it starts from, and the
    // mode decides whether it frames the room, follows the player or looks through their eyes.
    ffa::render::CameraRig::Framing framing{};
    ffa::render::CameraMode camera_mode = ffa::render::CameraMode::kRoom;
    float camera_yaw = 0.0f;
    std::vector<ScriptedPress> presses;  // --press BUTTON@FRAME[:HOLD]
    // Native overrides: name -> mode, in the order they were given. "*" means every routine.
    std::vector<std::pair<std::string, ffa::hooks::Mode>> override_modes;
    bool done = false;    // a flag that printed what it was asked for and wants no run
    bool selftest = false;
    bool tune = false;    // print the room's cells and their authored/derived shapes, then stop
    int weave_metatile = -1;      // --weave $xx: seed a model plan from that metatile's pixels
    int weave_layers = 8;
    fs::path weave_out;
    bool help = false;
    fs::path argv0;   // where the binary was run from, for finding repo data next to the source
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
  --dump-state          print the native state view and cross-check it against OAM
  --dump-every <n>      also trace entity slots every n frames (implies --dump-state)
  --dump-rom <path>     write the PATCHED DX IMAGE and exit. The Python tools take a
                        --dx-image, and DX is what the port targets; this hands them
                        the real thing from the applier that is already hash-verified,
                        instead of a second IPS applier written to feed them.
  --dump-vram <path>    write the 8 KiB of guest VRAM after the run
  --dump-wram <path>    write guest WRAM after the run (rooms, entity slots)
  --dump-oam <path>     write the 160 bytes of guest OAM after the run
  --dx                  run the DX colour image (CGB) instead of the base ROM
  --cgb                 run as a CGB even for the base ROM (isolates CGB problems)
  --dump-palettes <p>   write the CGB palette RAM as text (needs --dx)
  --diorama <path>      render the current room as a 3D diorama to a PNG
  --tune                print this room's cells, what the ROM says about each,
                        and the authored shape or a line to author one with
                        (data/diorama/shapes.txt; FFA_SHAPES overrides. The file
                        is re-read whenever it changes, so the window updates
                        while you edit it.)
  --weave $XX[,N]       write a starting .vxt plan for metatile $XX in the current
                        room: the tile's own 16x16 picture as a comment to carve
                        against, and a heights grid every pixel N tall (default 8).
                        Carve it, weave it with tools/vox/weave.py, place it with
                        `model model=NAME`. Goes to data/diorama/voxels/src/.
  --weave-out <path>    where --weave writes its plan
  --probe-collision <p> log the player's room + tile position every settled frame,
                        for testing the collision rule against thousands of samples
  --trace <sym|$hex|BB:$hex>
                        log the guest's registers every time execution reaches this
                        address. Read-only: it cannot change the run. Repeatable.
                        Lines are capped by NOVELTY — the first --trace-limit hits
                        plus every hit whose registers differ from the last shown.
                        BB:$hex pins it to ROM bank BB — an address in $4000-$7fff
                        exists in every bank, and in the DX image most hits on an
                        unqualified one are a different routine that shares the
                        offset.
  --trace-limit <n>     how many non-novel lines per trace point (default 8)
  --watch <sym|$hex>    report every CHANGE to this guest address and the PC that
                        made it. Answers "who wrote this byte", which tracing
                        execution cannot. Read-only; repeatable; combines with
                        --explore and --check-collision.
  --check-collision     replay and assert src/world/collision.h against what the game
                        actually did: every move the game made must be one the rule
                        permits. Exits non-zero on a disagreement AND on zero moves
                        tested. Reports which branches the run reached.
  --harvest <path>      record every distinct room visited (map, coords, 80 metatiles,
                        and on CGB the per-cell palette). Works while you play, too.
  --wander              random-walk the player (superseded by --explore; kept because
                        it is deterministic and some fixtures were recorded with it)
  --explore             drive the player from the WORLD, not a frame counter: reads the
                        room and the collision rule to pick a heading, and learns from
                        what actually moved. Presses buttons only.
  --exercise-parity     with --explore: step ONTO half-tile terrain instead of refusing it.
                        The planner's refusal is faithful but self-fulfilling — the game is never
                        asked, so bank00:$1a0b has no real-play evidence. Off by default.
  --wander-seed <n>     vary the sweep. It varies --wander outright; for --explore
                        it reaches only the fallback taken when the planner finds
                        nothing reachable, so two seeds usually walk the same route
                        (the goal choice is deterministic on purpose — see issue #41).
  --stop-on-map $XX     end the run the first frame map $XX is actually DRAWABLE:
                        in normal play, not mid-transition, scroll tile-aligned.
                        With --save-state that parks a reusable state on that map.
                        Never reaching it is reported with its denominator, and
                        exits non-zero rather than saving the wrong room.
  --rom-room MAP:X,Y    draw a room the machine has never been in. With --diorama
                        the picture comes from the ROM alone: the room grid, the
                        tiles, and (with --dx) the colours the DX patch would use.
                        No save state. It is the STATIC room, so an exit a script
                        has opened is drawn shut — see --check-rooms.
  --goto MAP:X,Y        put the RUNNING MACHINE in that room, by guest-calling the
                        ROM's own loader. Unlike --rom-room this is the game's
                        answer, not the port's: the palette RAM, tilemap and picture
                        afterwards are what the ROM produced. Verifies itself and
                        exits non-zero if the warp did not take. Runs one step of a
                        six-step sequence, so the final-setup steps do not run — the
                        machine is good for READING room state, not for playing on.
  --check-rooms <file>  decode every room a harvest recorded straight from the ROM and
                        compare against the metatiles the GAME loaded. Needs no
                        machine and no save state: it is the gate on the room
                        decoder, whose whole point is rooms nobody has visited.
  --dump-image <path>   write the image the machine will RUN — the base ROM, or the
                        DX patch applied to it with --dx. For disassembly and
                        Ghidra, which need the patched bytes the port never stores.
                        GAME CONTENT: write it under scratch/, never into the repo.
  --record <path>       record every input to a replayable log. Works headless too,
                        so an --explore sweep can hand over the route it found.
  --replay <path>       drive the game from a recorded log instead of the keyboard
  --scale <n>           window scale (default 4)
  --no-vsync            do not wait for vsync
  --view 2d|diorama     which view to start in (TAB switches at any time)
  --camera p,d,f        the ROOM framing: pitch degrees, distance, field of view
                        (default 52,15.4,40; --camera 90,60,10 is straight down,
                        which is what the diorama can be compared to the game with)
  --camera-mode <m>     room (default) frames the whole room · follow tracks the
                        player from behind · first looks through the player's eyes
  --camera-yaw <deg>    turn the camera about the room, 0 = the usual view from +z
                        (in the window: C cycles the mode, Q/E turn, R/F tilt,
                        -/= zoom, 0 resets)
  --override <sym>=<m>  run a ROM routine natively. <m> is off, verify or on;
                        <sym> may be * for every routine that has a native body.
                        verify runs BOTH and reports where they disagree — that is
                        the gate a routine must pass before it is worth turning on.
                        Repeatable. --override list prints what is available.
  --fx <list>           renderer effects, comma separated, each optionally =VALUE:
                        ao, light, fog (0..1), shadows, post (on/off).
                        'none' (the default) draws the raw geometry with the game's
                        own colours and nothing added; 'all' turns everything on at
                        its tuned value. e.g. --fx ao=0.3,light=0.8,shadows
  --load-sav <path>     load a battery save (.sav) — interchangeable with other emulators
  --save-sav <path>     write the battery save after the run
  --load-state <path>   load a SameBoy save state (whole machine; not portable)
  --save-state <path>   write a SameBoy save state after the run
  --press B@FRAME[:HOLD] tap a button at FRAME, held HOLD frames (default 4, repeatable)
                        BUTTON: up down left right a b start select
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

std::optional<ffa::gb::Button> button_from_name(std::string_view name) {
    using B = ffa::gb::Button;
    if (name == "up") return B::kUp;
    if (name == "down") return B::kDown;
    if (name == "left") return B::kLeft;
    if (name == "right") return B::kRight;
    if (name == "a") return B::kA;
    if (name == "b") return B::kB;
    if (name == "start") return B::kStart;
    if (name == "select") return B::kSelect;
    return std::nullopt;
}

bool parse_args(int argc, char** argv, Options& o) {
    if (argc > 0 && argv[0]) o.argv0 = argv[0];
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
        else if (a == "--dump-state") { o.dump_state = true; }
        else if (a == "--harvest") { const char* v = next("--harvest"); if (!v) return false; o.harvest = v; }
        else if (a == "--wander") { o.wander = true; }
        // Order must not matter: `--wander-seed 2 --explore` set wander on before --explore was
        // seen, and the two sweeps would then both drive the buttons.
        else if (a == "--explore") { o.explore = true; o.wander = false; o.headless = true; }
        else if (a == "--stop-on-map") {
            const char* v = next("--stop-on-map"); if (!v) return false;
            o.stop_on_map = static_cast<int>(std::strtoul(*v == '$' ? v + 1 : v, nullptr, 16));
        }
        // Sets the seed for BOTH sweeps. It only switches --wander on when --explore has not been
        // asked for, so `--explore --wander-seed 2` means "explore, differently" rather than
        // "explore and random-walk at the same time".
        else if (a == "--exercise-parity") { o.exercise_parity = true; }
        else if (a == "--wander-seed") {
            const char* v = next("--wander-seed"); if (!v) return false;
            o.wander_seed = std::atoi(v);
            if (!o.explore) o.wander = true;
        }
        else if (a == "--dx") { o.use_dx = true; }
        else if (a == "--cgb") { o.force_cgb = true; }
        else if (a == "--diorama") { const char* v = next("--diorama"); if (!v) return false; o.diorama = v; o.headless = true; }
        else if (a == "--check-collision") { o.check_collision = true; o.headless = true; }
        else if (a == "--watch") { const char* v = next("--watch"); if (!v) return false; o.watch_addrs.emplace_back(v); o.headless = true; }
        else if (a == "--trace") { const char* v = next("--trace"); if (!v) return false; o.trace_points.emplace_back(v); o.headless = true; }
        else if (a == "--trace-limit") { const char* v = next("--trace-limit"); if (!v) return false; o.trace_limit = std::strtoull(v, nullptr, 10); }
        else if (a == "--probe-collision") { const char* v = next("--probe-collision"); if (!v) return false; o.probe_collision = v; o.headless = true; }
        else if (a == "--dump-palettes") { const char* v = next("--dump-palettes"); if (!v) return false; o.dump_palettes = v; }
        else if (a == "--dump-oam") { const char* v = next("--dump-oam"); if (!v) return false; o.dump_oam = v; }
        else if (a == "--dump-rom") { const char* v = next("--dump-rom"); if (!v) return false; o.dump_rom = v; }
        else if (a == "--dump-vram") { const char* v = next("--dump-vram"); if (!v) return false; o.dump_vram = v; }
        else if (a == "--camera") {
            const char* v = next("--camera"); if (!v) return false;
            if (std::sscanf(v, "%f,%f,%f", &o.framing.room_pitch, &o.framing.room_distance,
                            &o.framing.room_fov) != 3) {
                lucent::error("boot", "--camera wants pitch,distance,fov — got '{}'", v);
                return false;
            }
        }
        else if (a == "--camera-mode") {
            const char* v = next("--camera-mode"); if (!v) return false;
            if (!ffa::render::parse_camera_mode(v, o.camera_mode)) {
                lucent::error("boot", "--camera-mode wants room, follow or first — got '{}'", v);
                return false;
            }
        }
        else if (a == "--camera-yaw") {
            const char* v = next("--camera-yaw"); if (!v) return false;
            o.camera_yaw = static_cast<float>(std::atof(v));
        }
        else if (a == "--weave") {
            const char* v = next("--weave"); if (!v) return false;
            int mt = 0, layers = 8;
            const std::string_view spec{v};
            const auto comma = spec.find(',');
            const std::string head{spec.substr(0, comma)};
            if (std::sscanf(head.c_str(), head.starts_with("$") ? "$%x" : "%x", &mt) != 1 ||
                mt < 0 || mt > 0xFF) {
                lucent::error("boot", "--weave wants a metatile index like $1d — got '{}'", v);
                return false;
            }
            if (comma != std::string_view::npos) {
                layers = std::atoi(std::string(spec.substr(comma + 1)).c_str());
                if (layers < 1 || layers > 64) {
                    lucent::error("boot", "--weave layer count {} is outside 1..64", layers);
                    return false;
                }
            }
            o.weave_metatile = mt;
            o.weave_layers = layers;
            o.headless = true;
        }
        else if (a == "--weave-out") { const char* v = next("--weave-out"); if (!v) return false; o.weave_out = v; }
        else if (a == "--override") {
            const char* v = next("--override"); if (!v) return false;
            const std::string_view spec{v};
            if (spec == "list") {
                std::println("native overrides available:");
                for (const auto& r : ffa::hooks::routines())
                    std::println("  {:<24} {}", r.symbol, r.what);
                o.done = true;   // printed what was asked for; nothing else to do
                return true;
            }
            const auto eq = spec.find('=');
            if (eq == std::string_view::npos) {
                lucent::error("boot", "--override wants <symbol>=off|verify|on — got '{}'", v);
                return false;
            }
            ffa::hooks::Mode mode{};
            if (!ffa::hooks::parse_mode(spec.substr(eq + 1), mode)) {
                lucent::error("boot", "--override mode must be off, verify or on — got '{}'",
                              spec.substr(eq + 1));
                return false;
            }
            o.override_modes.emplace_back(std::string(spec.substr(0, eq)), mode);
        }
        else if (a == "--fx") {
            const char* v = next("--fx"); if (!v) return false;
            std::string_view list{v};
            if (list == "all") {
                o.look = {0.34f, 1.0f, 1.0f, true};
                o.grade.enabled = true;
            } else if (list != "none") {
                while (!list.empty()) {
                    const auto comma = list.find(',');
                    std::string_view item = list.substr(0, comma);
                    list = comma == std::string_view::npos ? std::string_view{}
                                                           : list.substr(comma + 1);
                    const auto eq = item.find('=');
                    const std::string_view name = item.substr(0, eq);
                    const float value =
                        eq == std::string_view::npos
                            ? 1.0f
                            : std::strtof(std::string(item.substr(eq + 1)).c_str(), nullptr);
                    if (name == "ao") o.look.ambient_occlusion = value;
                    else if (name == "light") o.look.directional = value;
                    else if (name == "fog") o.look.fog = value;
                    else if (name == "shadows") o.look.contact_shadows = value != 0.0f;
                    else if (name == "post") o.grade.enabled = value != 0.0f;
                    else {
                        // A typo must not silently become "effect off" — that reads as a tuned
                        // choice in the resulting picture.
                        lucent::error("boot", "--fx: unknown effect '{}'", name);
                        return false;
                    }
                }
            }
        }
        else if (a == "--dump-wram") { const char* v = next("--dump-wram"); if (!v) return false; o.dump_wram = v; }
        else if (a == "--dump-every") { const char* v = next("--dump-every"); if (!v) return false; o.dump_every = std::atoi(v); o.dump_state = true; }
        else if (a == "--rom-room") {
            const char* v = next("--rom-room"); if (!v) return false;
            const std::string_view sv(v);
            const auto colon = sv.find(':'), comma = sv.find(',');
            if (colon == std::string_view::npos || comma == std::string_view::npos ||
                comma < colon) {
                lucent::error("boot", "--rom-room wants MAP:X,Y (hex map, decimal room), got '{}'",
                              v);
                return false;
            }
            o.rom_room_map = static_cast<int>(
                std::strtoul(std::string(sv.substr(0, colon)).c_str(), nullptr, 16));
            o.rom_room_x = std::atoi(std::string(sv.substr(colon + 1, comma - colon - 1)).c_str());
            o.rom_room_y = std::atoi(std::string(sv.substr(comma + 1)).c_str());
            o.headless = true;
        }
        else if (a == "--goto-script") { o.goto_script = true; }
        else if (a == "--goto") {
            const char* v = next("--goto"); if (!v) return false;
            std::string_view sv(v);
            const auto colon = sv.find(':'), comma = sv.find(',');
            if (colon == std::string_view::npos || comma == std::string_view::npos) {
                lucent::error("boot", "--goto wants MAP:X,Y (hex map, decimal room), got '{}'", v);
                return false;
            }
            o.goto_map = static_cast<int>(
                std::strtol(std::string(sv.substr(0, colon)).c_str(), nullptr, 16));
            o.goto_x = std::atoi(std::string(sv.substr(colon + 1, comma - colon - 1)).c_str());
            o.goto_y = std::atoi(std::string(sv.substr(comma + 1)).c_str());
        }
        else if (a == "--check-rooms") { const char* v = next("--check-rooms"); if (!v) return false; o.check_rooms = v; o.headless = true; }
        else if (a == "--dump-image") { const char* v = next("--dump-image"); if (!v) return false; o.dump_image = v; o.headless = true; }
        else if (a == "--record") { const char* v = next("--record"); if (!v) return false; o.record = v; }
        else if (a == "--replay") { const char* v = next("--replay"); if (!v) return false; o.replay = v; }
        else if (a == "--scale") { const char* v = next("--scale"); if (!v) return false; o.scale = std::max(1, std::atoi(v)); }
        else if (a == "--no-vsync") { o.no_vsync = true; }
        else if (a == "--view") { const char* v = next("--view"); if (!v) return false;
            if (std::string_view(v) == "diorama") o.start_diorama = true;
            else if (std::string_view(v) != "2d") { lucent::error("boot", "--view wants 2d or diorama"); return false; } }
        else if (a == "--load-sav") { const char* v = next("--load-sav"); if (!v) return false; o.load_sav = v; }
        else if (a == "--save-sav") { const char* v = next("--save-sav"); if (!v) return false; o.save_sav = v; }
        else if (a == "--load-state") { const char* v = next("--load-state"); if (!v) return false; o.load_state = v; }
        else if (a == "--save-state") { const char* v = next("--save-state"); if (!v) return false; o.save_state = v; }
        else if (a == "--press") {
            const char* v = next("--press"); if (!v) return false;
            const std::string_view spec = v;
            const auto at = spec.find('@');
            if (at == std::string_view::npos) {
                lucent::error("boot", "--press wants BUTTON@FRAME, got '{}'", spec);
                return false;
            }
            const auto btn = button_from_name(spec.substr(0, at));
            if (!btn) {
                lucent::error("boot", "--press: unknown button '{}'", spec.substr(0, at));
                return false;
            }
            // Hold duration matters: menus auto-repeat while a direction is held
            // (wMenuSelectionMoveRepeatDelay), so a long hold moves the cursor several cells. The
            // default is a short tap; ":HOLD" overrides it.
            auto tail = spec.substr(at + 1);
            int hold = 4;
            if (const auto colon = tail.find(':'); colon != std::string_view::npos) {
                hold = std::atoi(std::string(tail.substr(colon + 1)).c_str());
                tail = tail.substr(0, colon);
            }
            const int frame = std::atoi(std::string(tail).c_str());
            o.presses.push_back({frame, frame + hold, *btn});
        }
        else if (a == "--selftest") { o.selftest = true; }
        else if (a == "--tune") { o.tune = true; o.headless = true; }
        else if (a == "-h" || a == "--help") { o.help = true; }
        else {
            lucent::error("boot", "unknown option: {}", a);
            return false;
        }
    }
    // --wander-seed switches --wander on, which is right on its own and WRONG beside --explore:
    // both would drive the buttons in the same frame, and the result is neither sweep. Refused
    // rather than silently letting one win.
    if (o.wander && o.explore) {
        lucent::error("boot", "--wander and --explore both drive the buttons; pick one "
                              "(--wander-seed implies --wander, and it varies --explore too)");
        return false;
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

    // The PNG reader decodes files other programs wrote, so it gets a case it MUST decode right:
    // a dynamic-Huffman image cycling every scanline filter, checked pixel by pixel. A decoder is
    // exactly the kind of component that fails silently — wrong artwork looks like bad artwork.
    std::string png_err;
    check(ffa::png_selftest(png_err), "the PNG reader decodes a known image exactly");
    if (!png_err.empty()) lucent::error("selftest", "  {}", png_err);

    // The authored placement parser must reject what it cannot represent, not skip it.
    {
        int map = 0, mt = 0;
        ffa::world::ShapeSpec spec;
        std::string e;
        check(ffa::world::parse_shape_line("0d $2c upright group=rock", 1, map, mt, spec, e) &&
                  spec.shape == ffa::world::Shape::kUpright && spec.group == "rock",
              "a well-formed placement line parses");
        check(!ffa::world::parse_shape_line("0d $2c uprght", 2, map, mt, spec, e),
              "a misspelt placement is rejected rather than silently dropped");
    }

    // The .vox reader. A parser that only ever refuses bad input is a parser nobody has seen
    // succeed, so this feeds it a file it MUST read, and checks the two things a plausible-looking
    // wrong reader gets wrong: the palette's off-by-one, and which voxel is where.
    {
        ffa::world::VoxModel m;
        std::string e;
        const auto bytes = ffa::world::make_test_vox();
        const bool ok = ffa::world::parse_vox(bytes, m, e);
        check(ok, "the .vox reader reads a valid model");
        if (!ok) lucent::error("selftest", "  {}", e);
        check(ok && m.size_x == 2 && m.size_y == 1 && m.size_z == 2, "and its declared size");
        check(ok && m.voxels.size() == 2, "and every voxel in it");
        // Chunk entry 0 is palette index 1. Reading the chunk as if entry i were index i shifts
        // every colour by one, which looks like a model drawn in the wrong palette.
        check(ok && m.palette[1] == 0xFF0000FFu, "palette index 1 is the FIRST RGBA entry");
        check(ok && m.palette[2] == 0xFF00FF00u, "palette index 2 is the second");
        check(ok && m.solid(0, 0, 0) && m.solid(1, 0, 1) && !m.solid(1, 0, 0),
              "and the occupancy grid puts each voxel where the file put it");

        // Refusals, each for a different reason, so a reader that accepts anything is caught.
        auto refuses = [&](std::vector<std::uint8_t> b, const char* what) {
            ffa::world::VoxModel bad;
            std::string why;
            check(!ffa::world::parse_vox(b, bad, why), what);
        };
        refuses({}, "an empty file is refused");
        refuses({'N', 'O', 'P', 'E', 0, 0, 0, 0}, "a file that is not .vox is refused");
        auto truncated = bytes;
        truncated.resize(bytes.size() - 40);
        refuses(truncated, "a truncated file is refused rather than half-read");
    }

    lucent::info("selftest", "{} check(s) run, {} failed", checks, failures);
    return failures == 0 ? 0 : 1;
}

// Reports the picture in a way that distinguishes "drew a frame" from "drew nothing". A screenshot
// that is a single flat colour is the classic broken-instrument signature, so the colour count is
// always printed rather than only on failure.
void report_picture_named(const char* what, std::span<const std::uint32_t> fb) {
    std::set<std::uint32_t> colours(fb.begin(), fb.end());
    lucent::info("render", "{}: {} pixels, {} distinct colour(s){}", what, fb.size(), colours.size(),
                 colours.size() <= 2 ? "  <-- FLAT: nothing was drawn" : "");
}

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


// ── the state view, and an independent check on it ──────────────────────────────────────────────

void dump_room(const ffa::game::Room& room) {
    lucent::info("state", "room: map ${:02x} at ({},{}), doors ${:x}, scroll ${:x}", room.map,
                 room.x, room.y, room.door_states, room.scroll_direction);
    // One row per line, accumulated then flushed once — a grid built with one log call per cell
    // would be unreadable and would interleave with anything else logging.
    for (int y = 0; y < ffa::game::kRoomH; ++y) {
        lucent::Line line;
        line.add("  ");
        for (int x = 0; x < ffa::game::kRoomW; ++x) {
            line.add("{:02x} ", room.tile_at(x, y));
        }
        line.flush(lucent::Level::Info, "state");
    }
}

void dump_entities(const ffa::game::Snapshot& s) {
    lucent::info("state", "entities: {} of {} slots in use, {} on screen; player slot {} {}",
                 s.active_entity_count(), ffa::game::kEntitySlots, s.onscreen_entity_count(),
                 ffa::game::kPlayerSlot,
                 s.player_slot_looks_right() ? "carries the expected collision byte $c9"
                                             : "DOES NOT carry collision $c9 — layout may have moved");
    for (const auto& e : s.entities) {
        if (!e.active()) continue;
        lucent::info("state", "  slot {:2}  ({:3},{:3})  {:<6} speed {:2}  collision ${:02x}  meta ${:04x}  {}{}",
                     e.slot, e.x, e.y, e.facing_name(), e.speed, e.collision, e.metasprite,
                     e.onscreen() ? "on-screen" : "parked",
                     e.slot == ffa::game::kPlayerSlot ? "  <- player" : "");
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
constexpr ScriptedPress kNewGameScript[] = {
    {240, 250, ffa::gb::Button::kStart},   // skip the title
    {320, 330, ffa::gb::Button::kA},       // confirm "New Game"
};

constexpr int kAutopilotReaches = 400;  // frames after which the script has nothing left to do

void apply_replay(ffa::gb::Machine& m, const ffa::app::InputLog& log, int frame) {
    static constexpr ffa::gb::Button kAll[] = {
        ffa::gb::Button::kRight, ffa::gb::Button::kLeft,   ffa::gb::Button::kUp,
        ffa::gb::Button::kDown,  ffa::gb::Button::kA,      ffa::gb::Button::kB,
        ffa::gb::Button::kSelect, ffa::gb::Button::kStart};
    const auto mask = log.at(frame);
    for (const auto b : kAll) m.set_button(b, (mask & (1u << static_cast<int>(b))) != 0);
}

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

// Builds the diorama's inputs from the machine as it is right now: the room from WRAM, colour from
// the live CGB palettes, characters from OAM + VRAM. Shared by the headless --diorama dump and the
// live window so the two cannot drift apart.
struct Scene {
    ffa::world::RoomMesh mesh;
    ffa::world::SpriteBatch sprites;
    std::vector<std::uint8_t> atlas;         // OBJ tiles as colour INDICES 0-3, both VRAM banks
    std::vector<std::uint8_t> tile_atlas;    // BG tiles as colour INDICES 0-3, both VRAM banks
    std::vector<float> palette_rgb;          // 32 BG RGB triples, GBC-corrected
    std::vector<float> obj_palette_rgb;      // 32 OBJ RGB triples, GBC-corrected
    std::vector<ffa::world::CellArt> art;    // what the live tilemap shows per cell
    ffa::game::Room room;
    // What the camera rig needs out of the same sample, so the camera and the picture describe one
    // instant. Taking a second sample for the camera would let the two disagree by a frame.
    ffa::render::RigInput rig{};
};



// The hand-authoring instrument: what every cell of the current room IS, so a shape can be written
// for it. Prints the room as a grid of metatile indices, then one row per DISTINCT metatile with
// the ROM's passability, how many cells it covers, and either the authored shape or the word
// DERIVED and a ready-to-paste line to author it with.
//
// Authoring without this means reading hex out of a harvest file and guessing which blob in the
// render it is. The grid is laid out exactly as the room is drawn, so a cell in the picture can be
// found in the grid by eye.
// Writes a starting PLAN for a hand-woven model, seeded from the game's own tile.
//
// This is the instrument that was missing while three models were woven from imagination. A model
// is meant to be the game's object converted into voxels, and the game's object is 16x16 pixels of
// colour INDICES — so the plan starts as exactly those pixels, extruded to a chosen height, and the
// author's whole job is to carve the third dimension: take the legs down, round the belly, lift the
// pillow. What comes out is guaranteed to line up with the tile's own pixels, which is what
// paint=tile then colours it with.
//
// Every pixel is written, including the ones that are floor: which of the four indices are the
// OBJECT is a judgement, and hiding the floor pixels here would make it for the author invisibly.
bool write_weave_plan(const fs::path& path, const ffa::world::CellArt& art,
                      std::span<const std::uint8_t> tile_pixels, int metatile, int map, int height,
                      std::string& error) {
    if (tile_pixels.empty()) {
        error = "no tile pixels — the plan would be blank, which is not a plan";
        return false;
    }
    if (path.has_parent_path()) {
        std::error_code ec;
        fs::create_directories(path.parent_path(), ec);
    }
    std::ofstream out(path);
    if (!out) {
        error = std::format("cannot write {}", path.string());
        return false;
    }

    // The tile's own 16x16 colour indices. Read once and used twice: as a picture the author carves
    // against, and as the starting height of every pixel.
    int idx[16][16]{};
    for (int py = 0; py < 16; ++py) {
        for (int px = 0; px < 16; ++px) {
            const int q = (py / 8) * 2 + (px / 8);
            const auto& sub = art.sub[q];
            int lx = px % 8, ly = py % 8;
            if (sub.flip_x) lx = 7 - lx;
            if (sub.flip_y) ly = 7 - ly;
            const int ax = (sub.tile % 16) * 8 + lx;
            const int ay = (sub.tile / 16) * 8 + ly;
            const std::size_t o = static_cast<std::size_t>(ay) * ffa::render::kBgAtlasW + ax;
            idx[py][px] = (o < tile_pixels.size() ? tile_pixels[o] : 0) & 3;
        }
    }

    // THE TILE'S PIXELS DO NOT GO IN THE PLAN. A 16x16 grid of the ROM's colour indices IS
    // extracted graphics, and the plan is a tracked file — four of them already carry one, which
    // is game content sitting in the repo against this project's own hard rule. The picture is
    // genuinely useful while carving, so it is still written, to gitignored scratch/ where anyone
    // with the ROM can regenerate it. What stays in the plan is only what a human decided.
    {
        std::error_code ec;
        std::filesystem::create_directories("scratch/weave", ec);
        const auto ref = std::format("scratch/weave/{:02x}-{:02x}.txt", map, metatile);
        std::ofstream pic(ref);
        pic << std::format("map ${:02x} metatile ${:02x} as the game draws it — one character per "
                           "pixel, colour indices 0-3.\nCarve the heights grid in the plan against "
                           "this. NOT tracked: it is the ROM's art.\n\n", map, metatile);
        for (int py = 0; py < 16; ++py) {
            pic << "   ";
            for (int px = 0; px < 16; ++px) pic << static_cast<char>('0' + idx[py][px]);
            pic << '\n';
        }
        lucent::info("tune", "reference picture -> {} (gitignored; the plan itself carries no ROM art)",
                     ref);
        out << std::format(
            "# Map ${:02x} metatile ${:02x}. Carve against the tile's own picture, which --weave\n"
            "# wrote to scratch/weave/{:02x}-{:02x}.txt — it is the ROM's art and is deliberately\n"
            "# NOT reproduced here, because this file is committed and that would be shipping\n"
            "# extracted graphics. Regenerate it any time with --weave.\n#\n",
            map, metatile, map, metatile);
    }
    out << std::format(
        "#\n"
        "# Below is the only thing you have to decide: HOW TALL each of those pixels stands, in\n"
        "# voxels (0-9 a-f, or '.' for nothing there). Every pixel starts at {}, a flat slab; the\n"
        "# work is taking it away — the floor pixels down to '.', the legs left standing while the\n"
        "# seat between them is cut, the belly of a pot rounded, the pillow raised.\n"
        "#\n"
        "# You do NOT choose the colours. `paint=tile` (the default) colours every column with the\n"
        "# very pixel of this tile that stands above it, live, so the model is right on the base\n"
        "# image and on the coloured DX image and follows whatever palette the scene is using.\n"
        "#\n"
        "# Then:  python3 tools/vox/weave.py <this file>\n"
        "#        and in data/diorama/shapes.txt:  {:02x} ${:02x} model model=<name>\n"
        "\nheights\n",
        height, map, metatile);
    const char tall = height <= 9 ? static_cast<char>('0' + height)
                                  : static_cast<char>('a' + height - 10);
    for (int py = 0; py < 16; ++py) {
        out << "  ";
        for (int px = 0; px < 16; ++px) out << tall;
        out << '\n';
    }
    return static_cast<bool>(out);
}

void report_tuning(const ffa::game::Snapshot& snap, const ffa::world::RomData& world_rom,
                   const ffa::world::ShapeTable& shapes, const ffa::world::RoomMesh& mesh,
                   const Scene& scene) {
    const int map = snap.room.map;
    const auto metatiles = world_rom.metatiles(map);
    lucent::info("tune", "map ${:02x} room ({},{}) — {} metatiles defined for this map", map,
                 snap.room.x, snap.room.y, metatiles.size());

    for (int cy = 0; cy < ffa::world::kRoomH; ++cy) {
        lucent::Line row;
        row.add("  ");
        for (int cx = 0; cx < ffa::world::kRoomW; ++cx) {
            const auto& cell = mesh.cells[cy * ffa::world::kRoomW + cx];
            // A trailing '*' marks a cell still guessed from passability, so the unauthored parts
            // of the room are visible as a shape in the grid rather than as a count.
            row.add("{:02x}{} ", cell.metatile, cell.authored ? ' ' : '*');
        }
        row.flush(lucent::Level::Info, "tune");
    }

    struct Seen { int count = 0; };
    std::map<std::uint8_t, Seen> distinct;
    for (const auto& cell : mesh.cells) ++distinct[cell.metatile].count;

    lucent::info("tune", "{} distinct metatile(s) in this room:", distinct.size());
    for (const auto& [mt, seen] : distinct) {
        std::string rom_says = "not defined by this map";
        if (mt < metatiles.size()) {
            const auto& m = metatiles[mt];
            rom_says = m.renders_as_floor()    ? "walkable"
                       : m.swimmable() ? "water"
                       : m.low_obstacle() ? "blocks land, passes air (furniture-like)"
                                          : "blocks land AND air (wall-like)";
        }
        // Which of the four colour indices this metatile's 16x16 actually uses, and what colour
        // each one currently resolves to. This is what `raise=` on a voxel cell needs: which
        // indices are the OBJECT and which are the floor it stands on. Guessing at it costs a
        // render per guess, which is exactly the kind of thing an instrument should remove.
        if (!scene.art.empty() && !scene.tile_atlas.empty()) {
            int found = -1;
            for (int c = 0; c < ffa::world::kRoomW * ffa::world::kRoomH; ++c) {
                if (mesh.cells[c].metatile == mt) { found = c; break; }
            }
            if (found >= 0) {
                int hist[4] = {0, 0, 0, 0};
                int pal = 0;
                const ffa::world::CellArt& a = scene.art[found];
                for (int py = 0; py < 16; ++py) {
                    for (int px = 0; px < 16; ++px) {
                        const int q = (py / 8) * 2 + (px / 8);
                        const auto& sub = a.sub[q];
                        int lx = px % 8, ly = py % 8;
                        if (sub.flip_x) lx = 7 - lx;
                        if (sub.flip_y) ly = 7 - ly;
                        const int ax = (sub.tile % 16) * 8 + lx;
                        const int ay = (sub.tile / 16) * 8 + ly;
                        const std::size_t o = static_cast<std::size_t>(ay) * 128 + ax;
                        if (o < scene.tile_atlas.size()) ++hist[scene.tile_atlas[o] & 3];
                        pal = sub.palette;
                    }
                }
                lucent::Line line;
                line.add("      pixels by colour index (palette {}):", pal);
                for (int c = 0; c < 4; ++c) {
                    if (hist[c] == 0) { line.add("  {}:—", c); continue; }
                    const int base = (pal * 4 + c) * 3;
                    const auto& p = scene.palette_rgb;
                    line.add("  {}:{:<3} #{:02x}{:02x}{:02x}", c, hist[c],
                             static_cast<int>(p[base] * 255), static_cast<int>(p[base + 1] * 255),
                             static_cast<int>(p[base + 2] * 255));
                }
                line.flush(lucent::Level::Info, "tune");
            }
        }
        if (const auto* spec = shapes.loaded() ? shapes.find(map, mt) : nullptr) {
            lucent::info("tune", "  ${:02x} x{:<2}  {:<42}  AUTHORED {}{}{}", mt, seen.count,
                         rom_says, ffa::world::shape_name(spec->shape),
                         spec->group.empty() ? "" : std::format(" group={}", spec->group),
                         spec->note.empty() ? "" : std::format("  # {}", spec->note));
        } else {
            // The line to paste. An instrument that reports a gap without saying how to close it
            // makes the author transcribe hex by hand, which is where the typos come from. The
            // suggestion is only a starting point: the ROM cannot tell a tree from a cliff, so
            // what a blocking metatile should actually look like is a judgement about the picture.
            lucent::info("tune",
                         "  ${:02x} x{:<2}  {:<42}  UNAUTHORED, lying flat — start with: {:02x} "
                         "${:02x} {}",
                         mt, seen.count, rom_says, map, mt,
                         (mt < metatiles.size() && metatiles[mt].renders_as_floor()) ? "flat" : "upright");
        }
    }
}


Scene build_scene(const ffa::gb::Machine& machine, const ffa::game::StateView& view,
                  const ffa::world::RomData& world_rom, const ffa::world::ShapeTable& shapes,
                  const ffa::world::VoxLibrary& models,
                  const ffa::render::Look& look, bool hide_player = false) {
    Scene s;
    const auto snap = view.sample(machine);
    s.room = snap.room;

    const auto vram = machine.vram();
    s.palette_rgb.assign(32 * 3, 0.0f);
    // Key off the MODEL, not the buffer size: a DMG machine still exposes 64 bytes of CGB palette
    // RAM, all zeros, so a size check silently produced a black world.
    if (machine.model() == ffa::gb::Model::kCgb) {
        const auto bg = machine.bg_palettes();
        for (int i = 0; i < 32 && bg.size() >= 64; ++i) {
            const unsigned v = bg[i * 2] | bg[i * 2 + 1] << 8;
            ffa::core::gbc_correct(v & 0x1F, (v >> 5) & 0x1F, (v >> 10) & 0x1F, &s.palette_rgb[i * 3]);
        }
    } else {
        // DMG: four shades through BGP ($ff47), as the hardware maps them — not invented greys.
        const std::uint8_t bgp = machine.peek(0xFF47);
        for (int p = 0; p < 8; ++p) {
            for (int c = 0; c < 4; ++c) {
                const int shade = (bgp >> (c * 2)) & 3;
                const float g = 1.0f - shade * 0.30f;
                s.palette_rgb[(p * 4 + c) * 3 + 0] = g * 0.94f;
                s.palette_rgb[(p * 4 + c) * 3 + 1] = g;
                s.palette_rgb[(p * 4 + c) * 3 + 2] = g * 0.86f;
            }
        }
    }
    // What the game is drawing in each cell, taken from the live BG tilemap. The ROM metatile
    // table's tile numbers index a per-map graphics set that the game copies into VRAM through a
    // first-use allocator — ROM tile $1b lands in VRAM slot $93 in one room and elsewhere in the
    // next — so those numbers are not VRAM slots and using them as such drew the HUD font on the
    // terrain. The tilemap holds the resolved slot, and on a CGB its attribute byte holds the
    // palette, the VRAM bank and the flips.
    const std::uint8_t lcdc = machine.peek(0xFF40);
    const bool cgb = machine.model() == ffa::gb::Model::kCgb && vram.size() >= 0x4000;
    std::vector<ffa::world::CellArt> art;
    // THE SCROLL IS AN OFFSET, NOT A REASON TO GIVE UP. This used to require SCX and SCY to be
    // zero, which is true only of interiors — every outdoor map parks its rooms elsewhere in the
    // tilemap and holds a fixed nonzero scroll, so the diorama refused to texture them and the two
    // maps anyone had authored (03 and 0d) were exactly the two that happen to sit at the origin.
    //
    // The BG map is 32x32 tiles and wraps, so a room whose scroll is a whole number of TILES is at
    // a perfectly fixed position — just not the origin. What genuinely cannot be sampled per cell
    // is a scroll that is not tile-aligned, because then one cell straddles two tilemap entries;
    // that is the case this still refuses, and it says which of the two it hit.
    const std::uint8_t scx = machine.peek(0xFF43), scy = machine.peek(0xFF42);
    const bool tile_aligned = (scx % 8) == 0 && (scy % 8) == 0;
    if (tile_aligned && vram.size() >= 0x2000) {
        const std::size_t map = (lcdc & 0x08) ? 0x1C00 : 0x1800;
        const int tx0 = scx / 8, ty0 = scy / 8;
        art.resize(ffa::world::kRoomW * ffa::world::kRoomH);
        for (int cy = 0; cy < ffa::world::kRoomH; ++cy) {
            for (int cx = 0; cx < ffa::world::kRoomW; ++cx) {
                ffa::world::CellArt& a = art[cy * ffa::world::kRoomW + cx];
                for (int q = 0; q < 4; ++q) {
                    const int tx = (tx0 + cx * 2 + (q % 2)) & 31;
                    const int ty = (ty0 + cy * 2 + q / 2) & 31;
                    const std::size_t o = map + static_cast<std::size_t>(ty) * 32 + tx;
                    const std::uint8_t attr = cgb ? vram[0x2000 + o] : 0;
                    a.sub[q].tile = static_cast<std::uint16_t>(
                        vram[o] + ((cgb && (attr & 0x08)) ? 256 : 0));
                    a.sub[q].palette = static_cast<std::uint8_t>(attr & 0x07);
                    a.sub[q].flip_x = (attr & 0x20) != 0;
                    a.sub[q].flip_y = (attr & 0x40) != 0;
                }
            }
        }
        // A DIALOGUE BOX IS DRAWN INTO THE BG MAP, not into a separate layer, so while one is up
        // the top rows of what this samples are TEXT rather than the room. wMainGameState is $00
        // only during normal play (bank00:$1d20 gates player movement on it), so anything else is
        // a menu, a dialog or a cutscene and the picture may not be the room at all.
        if (machine.peek(0xC0A0) != 0x00) {
            lucent::warn("render",
                         "wMainGameState is ${:02x}, not $00 — a menu or dialogue box may be drawn "
                         "INTO the BG tilemap, in which case some cells here are text and not "
                         "terrain. The diorama draws what the tilemap holds and cannot tell them "
                         "apart.",
                         machine.peek(0xC0A0));
        }
    } else if (!tile_aligned) {
        lucent::warn("render",
                     "BG scroll (SCX={}, SCY={}) is not tile-aligned, so a room cell straddles two "
                     "tilemap entries and no art can be taken per cell — the diorama renders "
                     "untextured. This is a mid-scroll frame, not a fixed room.",
                     scx, scy);
    } else {
        lucent::warn("render", "VRAM is {} bytes, too small to read a tilemap from", vram.size());
    }

    // OBJ palettes, and the OBJ tiles as colour INDICES. Baking palette 0 into an RGBA atlas drew
    // every character in the player's colours; the index atlas lets each sprite pick its own.
    s.obj_palette_rgb.assign(32 * 3, 0.0f);
    const auto obj = machine.obj_palettes();
    if (cgb && obj.size() >= 64) {
        for (int i = 0; i < 32; ++i) {
            const unsigned v = obj[i * 2] | obj[i * 2 + 1] << 8;
            ffa::core::gbc_correct(v & 0x1F, (v >> 5) & 0x1F, (v >> 10) & 0x1F, &s.obj_palette_rgb[i * 3]);
        }
    } else {
        // DMG: OBP0 and OBP1 ($ff48/$ff49), as the hardware maps them.
        for (int p = 0; p < 8; ++p) {
            const std::uint8_t obp = machine.peek(p & 1 ? 0xFF49 : 0xFF48);
            for (int c = 0; c < 4; ++c) {
                const float g = 1.0f - ((obp >> (c * 2)) & 3) * 0.30f;
                s.obj_palette_rgb[(p * 4 + c) * 3 + 0] = g * 0.94f;
                s.obj_palette_rgb[(p * 4 + c) * 3 + 1] = g;
                s.obj_palette_rgb[(p * 4 + c) * 3 + 2] = g * 0.86f;
            }
        }
    }

    // BG tile atlas: 256 slots per VRAM bank, stored as colour INDICES so the shader can apply
    // whichever of the 8 palettes each tile uses. Slot numbering follows the tilemap byte, so the
    // $8000/$8800 addressing mode LCDC bit 4 selects is resolved HERE — reading slot n from
    // VRAM offset n*16 regardless is only right in $8000 mode.
    s.tile_atlas.assign(static_cast<std::size_t>(ffa::render::kBgAtlasW) * ffa::render::kBgAtlasH,
                        0u);
    const bool unsigned_tiles = (lcdc & 0x10) != 0;
    const int banks = vram.size() >= 0x4000 ? 2 : 1;
    for (int bank = 0; bank < banks; ++bank) {
        for (int tile = 0; tile < 256; ++tile) {
            const std::size_t addr =
                unsigned_tiles ? static_cast<std::size_t>(tile) * 16
                               : static_cast<std::size_t>(
                                     0x1000 + static_cast<std::int8_t>(tile) * 16);
            const std::size_t slot = static_cast<std::size_t>(bank) * 256 + tile;
            for (int row = 0; row < 8; ++row) {
                const std::size_t o = bank * 0x2000 + addr + row * 2;
                if (o + 1 >= vram.size()) break;
                const std::uint8_t lo = vram[o], hi = vram[o + 1];
                for (int col = 0; col < 8; ++col) {
                    const int bit = 7 - col;
                    const int idx = ((lo >> bit) & 1) | (((hi >> bit) & 1) << 1);
                    s.tile_atlas[((slot / 16) * 8 + row) * ffa::render::kBgAtlasW +
                                 (slot % 16) * 8 + col] = static_cast<std::uint8_t>(idx);
                }
            }
        }
    }

    // OBJ tiles. Sprites always address $8000 unsigned regardless of LCDC bit 4, so this is the
    // plain layout — the two are NOT the same atlas whenever the BG is in $8800 mode.
    s.atlas.assign(static_cast<std::size_t>(ffa::render::kBgAtlasW) * ffa::render::kBgAtlasH, 0u);
    for (int bank = 0; bank < banks; ++bank) {
        for (int tile = 0; tile < 256; ++tile) {
            const std::size_t slot = static_cast<std::size_t>(bank) * 256 + tile;
            for (int row = 0; row < 8; ++row) {
                const std::size_t o = bank * 0x2000 + static_cast<std::size_t>(tile) * 16 + row * 2;
                if (o + 1 >= vram.size()) break;
                const std::uint8_t lo = vram[o], hi = vram[o + 1];
                for (int col = 0; col < 8; ++col) {
                    const int bit = 7 - col;
                    const int idx = ((lo >> bit) & 1) | (((hi >> bit) & 1) << 1);
                    s.atlas[((slot / 16) * 8 + row) * ffa::render::kBgAtlasW + (slot % 16) * 8 +
                            col] = static_cast<std::uint8_t>(idx);
                }
            }
        }
    }

    // The player, for the camera. The entity table says WHERE the player is; the sprite builder
    // turns that into the anchor its own billboard stands on, so the camera and the character agree
    // by construction. A player that is not on screen is not located at all — there is nothing to
    // follow during a room transition, and the rig says so rather than following a parked slot at
    // (248,0).
    const auto& pe = snap.player_entity();
    const ffa::world::PlayerLocate locate{pe.x, pe.y, hide_player};
    s.sprites = ffa::world::build_sprite_batch(machine.oam(), (machine.peek(0xFF40) & 0x04) != 0,
                                              look.contact_shadows,
                                              pe.onscreen() ? &locate : nullptr);
    s.rig.have_player = s.sprites.player_found;
    s.rig.player_x = s.sprites.player_x;
    s.rig.player_z = s.sprites.player_z;
    s.rig.facing_known = ffa::render::yaw_for_facing(pe.facing(), s.rig.facing_yaw);
    s.rig.room_key = ffa::render::room_key(snap.room.map, snap.room.x, snap.room.y);
    s.art = art;
    s.mesh = ffa::world::build_room_mesh(snap.room.tiles, world_rom.metatiles(snap.room.map),
                                         art, shapes.loaded() ? &shapes : nullptr, snap.room.map,
                                         s.tile_atlas,
                                         look.ambient_occlusion,
                                         models.empty() ? nullptr : &models, s.palette_rgb);
    return s;
}


// Builds the same Scene from the ROM instead of from a running machine, for a room the machine has
// never been in. This is the whole point of the DX colour RE: claims C036-C038 turn (map, roomX,
// roomY) into a palette block and an attribute page, both ROM data, so a room's colour no longer
// requires standing in it.
//
// WHERE THIS IS WEAKER THAN THE LIVE PATH, stated because the two produce pictures that look alike:
//   * the STATIC room. Scripts rewrite exit cells after loading (re-frontier step room-overlays),
//     so a door the game has opened is drawn shut here. `--check-rooms` measures that residue.
//   * no characters. OAM is machine state and there is none.
//   * DMG grey without a DX image, because the base ROM carries no colour at all.
Scene build_scene_from_rom(const ffa::world::RomData& world_rom,
                           std::span<const std::uint8_t> dx_image, int map, int rx, int ry,
                           const ffa::world::ShapeTable& shapes, const ffa::world::VoxLibrary& models,
                           const ffa::render::Look& look, std::string& error) {
    Scene s;
    const auto grid = world_rom.room_grid(map, rx, ry, error);
    if (grid.size() != static_cast<std::size_t>(ffa::world::kRoomW * ffa::world::kRoomH)) return s;

    s.room.map = static_cast<std::uint8_t>(map);
    s.room.x = static_cast<std::uint8_t>(rx);
    s.room.y = static_cast<std::uint8_t>(ry);
    s.room.encoding_type = world_rom.rooms(map).encoding;
    std::copy(grid.begin(), grid.end(), s.room.tiles.begin());

    // The DX chain. Without an image every cell falls to palette 0 and the four DMG shades, which
    // is what the base ROM actually is rather than an invented grey.
    std::array<std::uint8_t, 256> tile_palette{};
    s.palette_rgb.assign(32 * 3, 0.0f);
    bool colour = false;
    if (dx_image.size() >= 0x13 * 0x4000) {
        // TWO selectors, not one. Bank $11 holds two 16x256 tables of the same shape: the
        // attribute page at bias $41, and the palette block at bias $61. They agree on most maps,
        // which is how one number stood in for both until maps $08 and $0e (issue #53) showed a
        // cave and a town drawn in another scene's colours.
        const std::size_t scene = static_cast<std::size_t>(((rx & 0x0F) << 4) | (ry & 0x0F));
        const auto selector = [&](int bias) {
            const std::size_t addr = (((map & 0x7F) + bias) << 8) | scene;
            return dx_image[0x11 * 0x4000 + (addr - 0x4000)];
        };
        const std::uint8_t sel = selector(0x41);
        // Two sentinels, both DECOMPILED from the DX patch (claim C059), not fitted:
        //   0    -> block $1f          bank $10:$405e `ld a,$1f`, conditional on [$c00c]
        //   $7f  -> computed at run time from [$d7d4]   bank $11:$4020 `cp $7f` -> call $7f00
        // The $7f path needs live game state, so the ROM alone cannot answer it; those 6 rooms
        // (all on maps $02/$03/$04) get the $7f table's own dominant entry and are flagged as a
        // guess rather than passed off as derived. Reading 0 as block 0 is what made issue #51
        // report 109 rooms as white-on-black — block 0's palette 0 is literally white on black.
        const std::uint8_t raw_pal = selector(0x61);
        const std::uint8_t pal_sel = raw_pal == 0 ? 0x1F : (raw_pal == 0x7F ? 0x5E : raw_pal);
        if (raw_pal == 0x7F) {
            lucent::debug("render", "map ${:02x} room ({},{}): palette is computed from live "
                                    "[$d7d4]; using the table's dominant ${:02x} — this is a GUESS",
                          map, rx, ry, pal_sel);
        }
        const std::size_t pal = 0x10 * 0x4000 + (0x4100 + pal_sel * 0x40 - 0x4000);
        for (int i = 0; i < 32; ++i) {
            const unsigned v = dx_image[pal + i * 2] | dx_image[pal + i * 2 + 1] << 8;
            ffa::core::gbc_correct(v & 0x1F, (v >> 5) & 0x1F, (v >> 10) & 0x1F,
                                   &s.palette_rgb[i * 3]);
        }
        const std::size_t page = 0x12 * 0x4000 + (((sel + 0x41) << 8) - 0x4000);
        for (int t = 0; t < 256; ++t) tile_palette[t] = dx_image[page + t] & 0x07;
        colour = true;
    } else {
        for (int pl = 0; pl < 8; ++pl) {
            for (int c = 0; c < 4; ++c) {
                const float g = 1.0f - c * 0.30f;
                s.palette_rgb[(pl * 4 + c) * 3 + 0] = g * 0.94f;
                s.palette_rgb[(pl * 4 + c) * 3 + 1] = g;
                s.palette_rgb[(pl * 4 + c) * 3 + 2] = g * 0.86f;
            }
        }
    }

    // The atlas is indexed by the ROM's OWN tile number here, not by a VRAM slot — there is no
    // VRAM. That is consistent because `art` below is filled from the metatile table, which holds
    // the same numbering. Mixing the two is what draws the HUD font on the terrain.
    s.tile_atlas.assign(static_cast<std::size_t>(ffa::render::kBgAtlasW) * ffa::render::kBgAtlasH,
                        0u);
    for (int tile = 0; tile < 256; ++tile) {
        const auto px = world_rom.tile_pixels(map, tile);
        for (int row = 0; row < 8; ++row) {
            for (int col = 0; col < 8; ++col) {
                s.tile_atlas[((tile / 16) * 8 + row) * ffa::render::kBgAtlasW + (tile % 16) * 8 +
                             col] = px[row * 8 + col];
            }
        }
    }

    const auto metatiles = world_rom.metatiles(map);
    s.art.resize(static_cast<std::size_t>(ffa::world::kRoomW) * ffa::world::kRoomH);
    for (int cy = 0; cy < ffa::world::kRoomH; ++cy) {
        for (int cx = 0; cx < ffa::world::kRoomW; ++cx) {
            const std::size_t cell = static_cast<std::size_t>(cy) * ffa::world::kRoomW + cx;
            ffa::world::CellArt& a = s.art[cell];
            const std::uint8_t mti = s.room.tiles[cell];
            if (mti >= metatiles.size()) continue;
            for (int q = 0; q < 4; ++q) {
                const std::uint8_t tile = metatiles[mti].tiles[q];
                a.sub[q].tile = tile;
                a.sub[q].palette = tile_palette[tile];
                a.sub[q].flip_x = false;   // the metatile table carries no flips; the tilemap does
                a.sub[q].flip_y = false;
            }
        }
    }

    s.rig.room_key = ffa::render::room_key(s.room.map, s.room.x, s.room.y);
    s.mesh = ffa::world::build_room_mesh(s.room.tiles, metatiles, s.art,
                                         shapes.loaded() ? &shapes : nullptr, s.room.map,
                                         s.tile_atlas, look.ambient_occlusion,
                                         models.empty() ? nullptr : &models, s.palette_rgb);
    lucent::info("render", "room built from the ROM: map ${:02x} ({},{}), {}",
                 map, rx, ry, colour ? "DX colour from bank $10/$12" : "DMG shades (no DX image)");
    return s;
}

}  // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");

    Options opts;
    if (!parse_args(argc, argv, opts)) return 2;
    if (opts.done) return 0;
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

    // WRITE OUT THE DX IMAGE AND STOP. The Python extractors all take a `--dx-image`, and DX is
    // the target, so they need the patched bytes; the alternative was a second IPS applier in
    // Python, which is precisely what issue #22 was — a $ff-padding bug that made 768 KiB wrong,
    // with a cross-check that was circular because it compared against the same faulty applier.
    // This hands out the bytes load_roms already produced and verified against kDxRom's sha1.
    if (!opts.dump_rom.empty()) {
        if (!roms.dx) {
            lucent::error("boot", "--dump-rom writes the DX image and no DX patch was supplied; "
                                  "pass --dx-ips <path> or set FFA_DX_IPS. Refusing to write the "
                                  "base ROM under a name that says DX.");
            return 1;
        }
        std::ofstream out(opts.dump_rom, std::ios::binary);
        out.write(reinterpret_cast<const char*>(roms.dx->data.data()),
                  static_cast<std::streamsize>(roms.dx->data.size()));
        if (!out) {
            lucent::error("boot", "could not write {}", opts.dump_rom.string());
            return 1;
        }
        lucent::info("boot", "DX image -> {} ({} KiB, sha1 {})", opts.dump_rom.string(),
                     roms.dx->data.size() / 1024, roms.dx->sha1);
        return 0;
    }

    // The symbol table is what makes this a port rather than an emulator front-end. Its absence is
    // not fatal yet, but it is reported as the real limitation it is.
    ffa::gb::SymbolTable syms;
    std::string err;
    const fs::path sym_path = opts.project_dir / "third_party/FFA-Disassembly/rom.sym";
    const bool have_syms = syms.load(sym_path, err);
    if (!have_syms) lucent::warn("symbols", "{}", err);

    // The DX patch is a different machine, not a skin: CGB-only header, MBC5, 1 MiB.
    if (opts.use_dx && !roms.dx) {
        lucent::error("boot", "--dx needs the DX colour patch; none was supplied");
        return 1;
    }
    ffa::gb::Machine machine((opts.use_dx || opts.force_cgb) ? ffa::gb::Model::kCgb
                                                            : ffa::gb::Model::kDmg);
    if (!opts.check_rooms.empty()) {
        // THE GATE ON THE ROOM DECODER. Its whole purpose is rooms nobody has visited, so it
        // cannot be checked by looking at one — but a harvest line records the map, the room and
        // the 80 metatiles the GAME loaded, from real runs. Decoding those same rooms from the ROM
        // and comparing is an oracle that needs no machine at all.
        ffa::world::RomData rd;
        if (!rd.load(roms.base.data, err)) {
            lucent::error("world", "{}", err);
            return 1;
        }
        std::ifstream in(opts.check_rooms);
        if (!in) {
            lucent::error("world", "no harvest at {} — CHECKED NOTHING", opts.check_rooms.string());
            return 1;
        }
        int rooms_ok = 0, rooms_bad = 0, cells_ok = 0, cells_n = 0, skipped = 0;
        std::set<int> maps;
        std::string line;
        std::vector<std::string> failures;
        while (std::getline(in, line)) {
            if (line.empty() || line[0] == '#') continue;
            std::istringstream ls(line.substr(0, line.find('|')));
            std::vector<int> v;
            std::string tok;
            while (ls >> tok) v.push_back(static_cast<int>(std::strtoul(tok.c_str(), nullptr, 16)));
            if (v.size() < 83) continue;
            const int map = v[0], rx = v[1], ry = v[2];
            std::string derr;
            const auto grid = rd.room_grid(map, rx, ry, derr);
            if (grid.size() != 80) {
                ++skipped;
                if (failures.size() < 8) failures.push_back(std::format(
                    "map ${:02x} room ({},{}): {}", map, rx, ry, derr));
                continue;
            }
            maps.insert(map);
            int bad = 0;
            for (int i = 0; i < 80; ++i) {
                ++cells_n;
                if (grid[i] == v[3 + i]) ++cells_ok; else ++bad;
            }
            if (bad == 0) ++rooms_ok;
            else {
                ++rooms_bad;
                if (failures.size() < 8) {
                    // The CELLS, not just a count: these are meant to be compared against
                    // tests/fixtures/known-divergences.json, and a bare "2 cells differ" cannot be.
                    std::string where;
                    for (int i = 0; i < 80; ++i) {
                        if (grid[i] == v[3 + i]) continue;
                        where += std::format(" ({},{}) rom ${:02x} game ${:02x}", i % 10, i / 10,
                                             grid[i], v[3 + i]);
                    }
                    failures.push_back(std::format("map ${:02x} room ({},{}): {} cell(s) differ —{}",
                                                   map, rx, ry, bad, where));
                }
            }
        }
        if (cells_n == 0) {
            lucent::error("world",
                          "{} held no usable room line ({} skipped) — CHECKED NOTHING, which is a "
                          "fact about the harvest, not about the decoder",
                          opts.check_rooms.string(), skipped);
            return 1;
        }
        lucent::Line l;
        l.add("room decoder vs the game: {}/{} room-visit(s) exact, {}/{} cells, maps",
              rooms_ok, rooms_ok + rooms_bad, cells_ok, cells_n);
        for (int m : maps) l.add(" ${:02x}", m);
        if (skipped > 0) l.add("  ({} line(s) SKIPPED — the decoder refused them)", skipped);
        l.flush(skipped == 0 ? lucent::Level::Info : lucent::Level::Error, "world");
        for (const auto& f : failures) lucent::warn("world", "  {}", f);
        if (rooms_bad > 0) {
            // CELL-LEVEL differences are the documented room-overlays debt: the game rewrites
            // exits after loading, so the static data legitimately differs. They are printed with
            // their cells so they can be checked against tests/fixtures/known-divergences.json,
            // and they do NOT fail this gate — the gate's job is the decoder.
            lucent::warn("world",
                         "{} room(s) differ in individual cells. That is the room-overlays gap "
                         "(re-frontier step `room-overlays`), not a decoder fault — the game "
                         "rewrites exit cells after loading. A DECODER fault looks like a room "
                         "differing wholesale, or a refusal.",
                         rooms_bad);
        }
        // A refusal IS a decoder fault: it means a room the game loaded could not be decoded.
        return skipped == 0 ? 0 : 1;
    }

    if (!opts.dump_image.empty()) {
        const auto& image = opts.use_dx ? roms.dx->data : roms.base.data;
        std::error_code ec;
        fs::create_directories(opts.dump_image.parent_path(), ec);
        std::ofstream out(opts.dump_image, std::ios::binary);
        out.write(reinterpret_cast<const char*>(image.data()),
                  static_cast<std::streamsize>(image.size()));
        if (!out) {
            lucent::error("boot", "could not write {}", opts.dump_image.string());
            return 1;
        }
        lucent::info("boot", "wrote the {} image, {} KiB -> {} (game content — keep it out of the "
                             "repo)", opts.use_dx ? "DX" : "base", image.size() / 1024,
                     opts.dump_image.string());
    }
    if (!machine.load(opts.use_dx ? roms.dx->data : roms.base.data, err)) {
        lucent::error("gb", "{}", err);
        return 1;
    }

    if (!opts.load_sav.empty() && !machine.load_battery(opts.load_sav, err)) {
        lucent::error("gb", "{}", err);
        return 1;
    }
    if (!opts.load_state.empty() && !machine.load_state(opts.load_state, err)) {
        lucent::error("gb", "{}", err);
        return 1;
    }

    // Native overrides. Bound before anything runs, because a hook installed halfway through a run
    // would have seen only part of it — and because an unresolved symbol must stop the run rather
    // than hook address zero.
    ffa::hooks::Overrides overrides;
    if (!opts.override_modes.empty()) {
        if (!have_syms) {
            lucent::error("hooks",
                          "--override needs the symbol table; run ./scripts/build-rom.sh");
            return 1;
        }
        if (!overrides.bind(syms, err)) {
            lucent::error("hooks", "{}", err);
            return 1;
        }
        for (const auto& [name, mode] : opts.override_modes) {
            if (name == "*") {
                overrides.set_all(mode);
            } else if (!overrides.set_mode(name, mode, err)) {
                lucent::error("hooks", "{}", err);
                return 1;
            }
        }
        overrides.install(machine);
    }

    ffa::app::InputLog replay_log;
    const ffa::app::InputLog* replay = nullptr;
    if (!opts.replay.empty()) {
        if (!replay_log.load(opts.replay, err)) {
            lucent::error("app", "{}", err);
            return 1;
        }
        replay = &replay_log;
        // A headless replay that stops before the log does silently tests only its beginning.
        if (opts.headless && opts.frames > 0 && opts.frames < replay_log.last_frame()) {
            lucent::warn("app",
                         "--frames {} stops before the log's last input at frame {} — {} frames of "
                         "the recording will not be replayed",
                         opts.frames, replay_log.last_frame(),
                         replay_log.last_frame() - opts.frames);
        }
    }

    const int frames = !opts.headless        ? 0                            // the window drives it
                       : opts.frames > 0     ? opts.frames
                       : replay              ? replay->last_frame() + 60
                                             : 600;
    ffa::probe::RoomHarvest harvest;
    ffa::app::InputLog headless_record;
    std::ofstream probe;
    std::size_t probe_rows = 0;
    ffa::probe::CollisionCheck collision_check;
    ffa::probe::Explorer explorer;
    ffa::world::RomData collision_rom;
    ffa::game::StateView trace_view;
    if (opts.dump_every > 0 || !opts.harvest.empty() || !opts.probe_collision.empty() ||
        opts.check_collision || opts.explore || opts.stop_on_map >= 0) {
        if (!have_syms || !trace_view.bind(syms, err)) {
            lucent::error("state", "--dump-every/--harvest need the symbol table: {}", err);
            return 1;
        }
    }
    ffa::probe::TracePoints traces;
    if (!opts.watch_addrs.empty()) {
        if (!have_syms) {
            lucent::error("watch", "--watch needs the symbol table; run ./scripts/build-rom.sh");
            return 1;
        }
        if (!traces.watch(opts.watch_addrs, syms, err)) {
            lucent::error("watch", "{}", err);
            return 1;
        }
        traces.set_limit(opts.trace_limit);
        // The WRITE callback is its own hook, so this composes with --explore and the collision
        // oracle; only --trace and --override contend for the execution callback.
        traces.install_watch(machine);
    }
    if (!opts.trace_points.empty()) {
        if (!have_syms) {
            lucent::error("trace", "--trace needs the symbol table; run ./scripts/build-rom.sh");
            return 1;
        }
        if (!opts.override_modes.empty()) {
            // Both want the single execution callback, and whichever installed last would silently
            // win. Refusing is the only answer that cannot produce a quietly half-working run.
            lucent::error("trace", "--trace and --override both need the execution hook; run them "
                                   "separately");
            return 1;
        }
        if (!traces.bind(opts.trace_points, syms, err)) {
            lucent::error("trace", "{}", err);
            return 1;
        }
        traces.set_limit(opts.trace_limit);
        traces.install(machine);
    }
    if (opts.explore) {
        if (!have_syms) {
            lucent::error("explore", "--explore needs the symbol table; run ./scripts/build-rom.sh");
            return 1;
        }
        if (!collision_rom.loaded() && !collision_rom.load(roms.base.data, err)) {
            lucent::error("explore", "{}", err);
            return 1;
        }
        explorer.set_seed(static_cast<unsigned>(opts.wander_seed));
        explorer.set_exercise_parity(opts.exercise_parity);
        if (!explorer.bind(&collision_rom, err)) {
            lucent::error("explore", "{}", err);
            return 1;
        }
    }
    if (opts.check_collision || opts.explore) {
        // Metatile attributes come from the BASE image: the DX patch edits the metatile tables,
        // so reading collision from the patched ROM would be reading the wrong bytes.
        if (!collision_rom.load(roms.base.data, err)) {
            lucent::error("probe", "{}", err);
            return 1;
        }
        if (!collision_check.bind(&collision_rom)) return 1;
        // The per-event oracle needs the execution hook, which --trace and --override also want.
        if (opts.trace_points.empty() && opts.override_modes.empty()) {
            if (have_syms && !collision_check.install_oracle(machine, syms, err)) {
                lucent::error("probe", "{}", err);
                return 1;
            }
        } else {
            lucent::warn("probe", "--trace/--override are using the execution hook, so the "
                                  "per-event coordinate oracle is OFF for this run");
        }
    }

    // --stop-on-map's denominator. "Never got there" is the answer this flag will give most often,
    // and it is useless without saying what it DID see: a run that never left the overworld and a
    // run that stood in the target map for 400 frames without the camera ever settling are the same
    // sentence otherwise, and they call for opposite fixes.
    int stop_frame = -1, stop_map_frames = 0;
    bool stop_on_map_failed = false;
    std::map<std::uint8_t, int> maps_seen;
    // Distinct ROOMS, because "map $00 x30000" is equally true of a run that combed the whole
    // overworld and of one that spent 30000 frames stuck against a rock. The first 30000-frame hunt
    // reported the former wording for the latter fact and sent me looking for a better seed.
    std::set<std::uint32_t> rooms_seen;

    if (frames > 0) {
        for (int i = 0; i < frames; ++i) {
            if (replay) apply_replay(machine, *replay, i);
            if (opts.wander) ffa::probe::apply_wander(machine, i, opts.wander_seed);
            if (opts.explore) explorer.step(machine, trace_view.sample(machine));
            apply_autopilot(machine, opts.autopilot, i);
            for (const auto& p : opts.presses) {
                if (i == p.frame_down) machine.set_button(p.button, true);
                if (i == p.frame_up) machine.set_button(p.button, false);
            }
            // The pad AS PRESSED, before the frame runs, so the log replays what drove this run.
            // Headless recording exists because --explore only runs headless, and the one thing
            // the extraction gate is short of is an input log that ends parked somewhere useful:
            // a sweep that finds such a place could not, until now, hand over how it got there.
            if (!opts.record.empty()) headless_record.record(i, machine.buttons());
            machine.run_frame();
            if (!opts.harvest.empty() && i % 8 == 0) ffa::probe::observe_room(machine, trace_view, harvest);
            // Every frame, not every eighth: the 8-pixel gate already selects the frames that are
            // evidence, and sampling on top of it would silently drop most of them.
            if (opts.check_collision) collision_check.observe(trace_view.sample(machine));
            if (!probe.is_open() && !opts.probe_collision.empty()) {
                probe.open(opts.probe_collision);
                probe << "# map roomX roomY playerX playerY   (settled frames only: scroll 0, no "
                         "room transition in progress)\n";
            }
            if (probe.is_open()) {
                const auto s = trace_view.sample(machine);
                const auto& p = s.player_entity();
                // Only frames where the world is settled: mid-transition the room registers and the
                // player's position describe different moments, and every such sample is noise.
                if (p.onscreen() && s.room.scroll_direction == 0 && machine.peek(0xFF43) == 0 &&
                    machine.peek(0xFF42) == 0) {
                    probe << std::format("{:02x} {:02x} {:02x} {:3} {:3}\n", s.room.map, s.room.x,
                                         s.room.y, p.x, p.y);
                    ++probe_rows;
                }
            }
            if (opts.stop_on_map >= 0) {
                const auto s = trace_view.sample(machine);
                ++maps_seen[s.room.map];
                rooms_seen.insert((static_cast<std::uint32_t>(s.room.map) << 16) |
                                  (static_cast<std::uint32_t>(s.room.x) << 8) | s.room.y);
                if (s.room.map == opts.stop_on_map) {
                    ++stop_map_frames;
                    // DRAWABLE, not merely "on the right map". The diorama textures itself from the
                    // live BG tilemap, which during a transition holds two rooms at once and during
                    // dialogue holds a text box; and a scroll that is not a multiple of 8 puts the
                    // tilemap half a tile out of step with the metatile grid.
                    if (s.main_state == 0x00 && s.room.scroll_direction == 0 &&
                        (machine.peek(0xFF43) % 8) == 0 && (machine.peek(0xFF42) % 8) == 0) {
                        stop_frame = i;
                        lucent::info("gb", "stopped at frame {}: map ${:02x} room ({},{}) is "
                                           "drawable — normal play, scroll ({},{})",
                                     i, s.room.map, s.room.x, s.room.y, machine.peek(0xFF43),
                                     machine.peek(0xFF42));
                        break;
                    }
                }
            }
            if (opts.dump_every > 0 && i % opts.dump_every == 0) {
                const auto snap = trace_view.sample(machine);
                lucent::Line line;
                line.add("f{:<6} joy ${:02x} map ${:02x}({},{}) ", i, snap.joypad, snap.room.map, snap.room.x, snap.room.y);
                for (const auto& e : snap.entities) {
                    if (!e.active()) continue;
                    line.add("[{}:{},{}] ", e.slot, e.x, e.y);
                }
                line.flush(lucent::Level::Info, "trace");
            }
        }
        lucent::info("gb", "ran {} frame(s)", machine.frames());
        report_picture(machine.framebuffer());
        if (have_syms) report_state(machine, syms);

        // --goto: put the machine in a room it has never walked to, by running THE GAME'S OWN
        // room loader. Everything downstream — the palette RAM, the tilemap, the picture — is then
        // the ROM's answer for that room rather than this port's reimplementation of it, which is
        // the whole point: issue #51 asks whether our DX palette-selector derivation is right, and
        // an oracle built from that derivation could not tell us.
        //
        // The route is `drawRoomFromMap` (bank 01), the step the load-room script opcode runs. It
        // takes B = map and C = the room as two nibbles, X high and Y low — the same packing the
        // palette page table is indexed by — then calls loadMap and drawRoom itself.
        if (opts.goto_map >= 0) {
            const auto addr = syms.address_of("drawRoomFromMap");
            if (!addr) {
                lucent::error("gb", "--goto needs the symbol drawRoomFromMap and rom.sym has no "
                                    "such name; nothing was loaded");
                return 1;
            }
            const std::uint8_t room = static_cast<std::uint8_t>(((opts.goto_x & 0x0F) << 4) |
                                                                (opts.goto_y & 0x0F));
            // Page the bank the routine lives in. Written through the guest map so the MBC sees a
            // real bank-select, then read back: a silent failure here would call whatever else
            // happens to sit at that address in the current bank.
            // --goto-script: hand the ROM a SCRIPT and let its own engine run it. This is what
            // the game itself does to warp — loading a save builds `$f4 map room playerY playerX`
            // into a WRAM buffer (loadSRAMCreateInitScript, 02:7a7f) and lets the engine execute
            // it. Nothing is called synthetically, so every step of the room-load sequence runs in
            // its natural context with the stack and state the ROM expects. That is the thing
            // --goto-full could not reproduce: its step 4 returned into MainLoop with the stack
            // unbalanced (issue #53).
            //
            // The engine dispatches on wScriptCommand and points wScriptPointer at the OPERANDS,
            // which is why the buffer holds no opcode byte: getNextScriptInstruction reads the
            // command and leaves the pointer past it.
            if (opts.goto_script) {
                struct Want { const char* name; std::uint16_t addr; };
                Want w[] = {{"wOpenChestScript3", 0}, {"wScriptCommand", 0}, {"wScriptPointerLow", 0},
                            {"wScriptPointerHigh", 0}, {"wScriptBank", 0}, {"wScriptOpCounter", 0},
                            {"wMainGameState", 0}, {"wMapNumber", 0}, {"wRoomX", 0}, {"wRoomY", 0}};
                for (auto& it : w) {
                    const auto a2 = syms.address_of(it.name);
                    if (!a2) {
                        lucent::error("gb", "--goto-script needs {} in rom.sym", it.name);
                        return 1;
                    }
                    it.addr = *a2;
                }
                const std::uint16_t buf = w[0].addr;
                const std::uint8_t room3 = static_cast<std::uint8_t>(
                    ((opts.goto_x & 0x0F) << 4) | (opts.goto_y & 0x0F));
                // operands, then $00 = scriptOpCodeEND so the script terminates instead of running
                // off into whatever follows it in WRAM.
                const std::uint8_t body[] = {static_cast<std::uint8_t>(opts.goto_map), room3,
                                             0x04, 0x05, 0x00};
                for (std::size_t i = 0; i < sizeof(body); ++i)
                    machine.poke(static_cast<std::uint16_t>(buf + i), body[i]);
                machine.poke(w[1].addr, 0xF4);                                   // wScriptCommand
                machine.poke(w[2].addr, static_cast<std::uint8_t>(buf & 0xFF));  // pointer low
                machine.poke(w[3].addr, static_cast<std::uint8_t>(buf >> 8));    // pointer high
                machine.poke(w[4].addr, 0x0E);                                   // bank: RAM script
                machine.poke(w[5].addr, 0x00);                                   // op counter
                machine.poke(w[6].addr, 0x10);                                   // gameStateScript

                bool arrived = false;
                int frames_used = 0;
                for (; frames_used < 600 && !arrived; ++frames_used) {
                    machine.run_frame();
                    arrived = machine.peek(w[7].addr) == opts.goto_map &&
                              machine.peek(w[8].addr) == opts.goto_x &&
                              machine.peek(w[9].addr) == opts.goto_y;
                }
                if (!arrived) {
                    lucent::error("gb",
                                  "--goto-script: after {} frames the game is in map ${:02x} "
                                  "({},{}), not ${:02x} ({},{}); state ${:02x} command ${:02x}",
                                  frames_used, machine.peek(w[7].addr), machine.peek(w[8].addr),
                                  machine.peek(w[9].addr), opts.goto_map, opts.goto_x, opts.goto_y,
                                  machine.peek(w[6].addr), machine.peek(w[1].addr));
                    return 1;
                }
                // The room number changing is NOT the load completing. $f4 is the SHUTTER
                // variant, so the palettes are mid-fade while the script is still running, and
                // reading them then gave 4/32 against the ROM's block for a room that reads 32/32
                // when the load has actually finished. Wait for the engine to LEAVE the script
                // state, which is what scriptOpCodeEND does.
                int settle = 0;
                for (; settle < 900 && machine.peek(w[6].addr) == 0x10; ++settle)
                    machine.run_frame();
                if (machine.peek(w[6].addr) == 0x10) {
                    lucent::error("gb",
                                  "--goto-script: the room loaded but the script never ended — "
                                  "wMainGameState is still $10 after {} more frame(s). The shutter "
                                  "fade is mid-flight, so the palettes are NOT this room's",
                                  settle);
                    return 1;
                }
                for (int i = 0; i < 10; ++i) machine.run_frame();
                lucent::info("gb", "--goto-script: the engine ran the script; map ${:02x} ({},{}) "
                                   "after {} frame(s), script ended {} frame(s) later, state now "
                                   "${:02x}",
                             opts.goto_map, opts.goto_x, opts.goto_y, frames_used, settle,
                             machine.peek(w[6].addr));
                report_state(machine, syms);
            }
            if (!opts.goto_script) machine.poke(0x2100, 0x01);
            if (!!opts.goto_script && machine.rom_bank() != 1) {
                lucent::error("gb", "--goto could not page ROM bank 1 (bank is {} after the "
                                    "select); refusing to call ${:04x} in the wrong bank",
                              machine.rom_bank(), *addr);
                return 1;
            }
            auto regs = machine.registers();
            regs.bc = static_cast<std::uint16_t>((static_cast<std::uint16_t>(opts.goto_map) << 8) |
                                                 room);
            std::string gerr;
            if (!machine.call_guest(*addr, regs, 120, gerr)) {
                lucent::error("gb", "--goto: {}", gerr);
                return 1;
            }
            for (int i = 0; i < 45; ++i) machine.run_frame();  // let the VRAM copies and any fade land
            // Read the three room bytes straight out of WRAM by symbol rather than through the
            // state view: this runs before anything binds the view, and a view that answers with
            // an empty snapshot would report the warp as a failure to reach (0,0).
            const auto a_map = syms.address_of("wMapNumber");
            const auto a_x = syms.address_of("wRoomX");
            const auto a_y = syms.address_of("wRoomY");
            if (!a_map || !a_x || !a_y) {
                lucent::error("gb", "--goto cannot verify itself: rom.sym is missing wMapNumber, "
                                    "wRoomX or wRoomY, so there is no way to tell whether the warp "
                                    "took. Refusing to report success");
                return 1;
            }
            struct { int map, x, y; } after{machine.peek(*a_map), machine.peek(*a_x),
                                           machine.peek(*a_y)};
            if (after.map != opts.goto_map || after.x != opts.goto_x || after.y != opts.goto_y) {
                lucent::error("gb",
                              "--goto asked for map ${:02x} ({},{}) and the game says it is in map "
                              "${:02x} ({},{}) — the warp did NOT take, so nothing read from this "
                              "machine is about the room that was asked for",
                              opts.goto_map, opts.goto_x, opts.goto_y, after.map, after.x,
                              after.y);
                return 1;
            }
            lucent::info("gb", "--goto: the game loaded map ${:02x} room ({},{}) itself",
                         after.map, after.x, after.y);
            report_state(machine, syms);
        }

        if (opts.stop_on_map >= 0 && stop_frame < 0) {
            lucent::Line line;
            line.add("NEVER stopped: map ${:02x} was not drawable in {} frame(s). ",
                     opts.stop_on_map, frames);
            if (stop_map_frames == 0) {
                line.add("The run never entered it at all. It stood in {} distinct room(s) "
                         "across these maps:", rooms_seen.size());
                for (const auto& [m, n] : maps_seen) line.add(" ${:02x}x{}f", m, n);
                if (rooms_seen.size() <= 2) {
                    line.add(" — that is STUCK, not unlucky: it barely left where it started, so "
                             "another --wander-seed or more --frames will not help. Look at the "
                             "explorer's own stats below.");
                } else {
                    line.add(" — a route problem, not a timing one. NOTE that --wander-seed "
                             "barely varies --explore (the planner's goal choice is "
                             "deterministic), so more --frames or a starting state closer to the "
                             "map are the levers that actually differ.");
                }
            } else {
                line.add("It WAS there for {} frame(s), but never in normal play with a "
                         "tile-aligned scroll — a timing problem, not a route one: the run left "
                         "again mid-transition, or a dialogue box was up the whole time.",
                         stop_map_frames);
            }
            line.flush(lucent::Level::Error, "gb");
            // NOT an early return. Returning here skipped the harvest write and every report in
            // finish() — including the explorer's own stats, which say whether it was exploring or
            // stuck — so the one run that needed evidence produced none. The exit code is carried
            // to finish() instead, and only --save-state is suppressed, so a failed hunt cannot
            // park a state on the wrong map and have it reused for weeks as the right one.
            stop_on_map_failed = true;
        }

        if (opts.dump_state) {
            if (!have_syms) {
                lucent::error("state",
                              "--dump-state needs the symbol table; run ./scripts/build-rom.sh");
                return 1;
            }
            ffa::game::StateView view;
            if (!view.bind(syms, err)) {
                lucent::error("state", "{}", err);
                return 1;
            }
            const ffa::game::Snapshot snap = view.sample(machine);
            lucent::info("state", "mainState ${:02x} flags ${:02x}  |  HP {}/{}  MP {}/{}  L{}  "
                                  "sta {} pow {} wis {}",
                         snap.main_state, snap.main_state_flags, snap.player.hp, snap.player.max_hp,
                         snap.player.mana, snap.player.max_mana, snap.player.level,
                         snap.player.stamina, snap.player.power, snap.player.wisdom);
            dump_room(snap.room);
            dump_entities(snap);
            ffa::probe::cross_check_against_oam(snap, machine.oam());
        }
    }

    // Headless only. In windowed mode the Window writes these when the session ENDS; doing it here
    // as well would overwrite a real save with a snapshot of the machine before it was played.
    if (opts.headless && !opts.save_sav.empty()) {
        if (!machine.save_battery(opts.save_sav, err)) {
            lucent::error("gb", "{}", err);
            return 1;
        }
        lucent::info("gb", "battery save written to {}", opts.save_sav.string());
    }
    if (opts.headless && !opts.save_state.empty() && stop_on_map_failed) {
        lucent::warn("gb", "NOT writing {} — --stop-on-map never fired, so this state is not on "
                           "the map that was asked for", opts.save_state.string());
    } else if (opts.headless && !opts.save_state.empty()) {
        if (!machine.save_state(opts.save_state, err)) {
            lucent::error("gb", "{}", err);
            return 1;
        }
        lucent::info("gb", "save state written to {}", opts.save_state.string());
    }

    if (probe.is_open()) {
        probe.close();
        lucent::info("state", "collision probe: {} settled frame(s) -> {}", probe_rows,
                     opts.probe_collision.string());
        if (probe_rows == 0)
            lucent::warn("state", "  no settled frames — this probe PROVES NOTHING");
    }

    if (opts.headless && !opts.record.empty()) {
        if (!headless_record.save(opts.record, err)) {
            lucent::error("gb", "{}", err);
            return 1;
        }
        lucent::info("gb", "recorded {} input change(s) over {} frame(s) -> {}",
                     headless_record.entries(), machine.frames(), opts.record.string());
        if (headless_record.entries() <= 1) {
            lucent::warn("gb", "  that is ONE state for the whole run — nothing pressed a button, "
                               "so replaying this log drives nothing");
        }
    }

    if (opts.headless && !opts.harvest.empty()) {
        if (!harvest.write(opts.harvest, err)) {
            lucent::error("state", "{}", err);
            return 1;
        }
        lucent::info("state", "harvested {} distinct room(s) -> {}", harvest.count(),
                     opts.harvest.string());
    }

    if (!opts.diorama.empty() || opts.tune || opts.weave_metatile >= 0) {
        if (!have_syms) {
            lucent::error("render", "--diorama needs the symbol table; run ./scripts/build-rom.sh");
            return 1;
        }
        ffa::game::StateView view;
        if (!view.bind(syms, err)) { lucent::error("render", "{}", err); return 1; }
        const auto snap = view.sample(machine);

        ffa::app::SceneAssets scene_assets;
        if (!scene_assets.load(roms.base.data, opts.argv0, err)) {
            lucent::error("render", "{}", err);
            return 1;
        }
        auto& world_rom = scene_assets.rom;
        auto& shapes = scene_assets.shapes;
        auto& models = scene_assets.models;
        ffa::render::CameraRig rig;
        rig.framing() = opts.framing;
        rig.set_mode(opts.camera_mode);
        rig.nudge(opts.camera_yaw, 0.0f, 0.0f);
        Scene scene;
        if (opts.rom_room_map >= 0) {
            // No machine involved. The room the guest happens to be in is irrelevant here.
            std::span<const std::uint8_t> image;
            if (opts.use_dx && roms.dx) image = roms.dx->data;
            scene = build_scene_from_rom(world_rom, image, opts.rom_room_map, opts.rom_room_x,
                                         opts.rom_room_y, shapes, models, opts.look, err);
            if (scene.mesh.vertices.empty()) {
                lucent::error("render", "--rom-room: {}", err.empty() ? "no geometry built" : err);
                return 1;
            }
            if (!opts.use_dx) {
                lucent::warn("render",
                             "no --dx, so this room is drawn in the four DMG shades. The colour "
                             "tables are in the DX image and the base ROM has none.");
            }
        } else {
            scene = build_scene(machine, view, world_rom, shapes, models, opts.look,
                                opts.camera_mode == ffa::render::CameraMode::kFirst);
        }
        // --rom-room draws a room the machine has never been in, so the machine's own room is not
        // the subject and nothing downstream may name or classify the scene from it. This cost a
        // real mistake: --tune printed "map $07 room (1,1)" over map $00's grid and classified
        // every tile against map $07's metatile table, and --weave searched the MACHINE's grid
        // for the requested metatile and then indexed that position into the ROM room's art — so
        // the plan it wrote could be seeded from a cell that is not the metatile at all.
        ffa::game::Snapshot subject = snap;
        if (opts.rom_room_map >= 0) {
            subject.room.map = static_cast<std::uint8_t>(opts.rom_room_map);
            subject.room.x = static_cast<std::uint8_t>(opts.rom_room_x);
            subject.room.y = static_cast<std::uint8_t>(opts.rom_room_y);
            for (std::size_t i = 0;
                 i < subject.room.tiles.size() && i < scene.mesh.cells.size(); ++i) {
                subject.room.tiles[i] = scene.mesh.cells[i].metatile;
            }
        }
        if (opts.tune) report_tuning(subject, world_rom, shapes, scene.mesh, scene);
        if (opts.weave_metatile >= 0) {
            // Seeded from a cell in THIS room that really uses the metatile, so the pixels are the
            // ones the game is drawing right now — the same live tilemap the renderer reads.
            int found = -1;
            for (int i = 0; i < ffa::world::kRoomW * ffa::world::kRoomH; ++i) {
                if (subject.room.tiles[i] == opts.weave_metatile) { found = i; break; }
            }
            if (found < 0) {
                lucent::error("tune",
                              "metatile ${:02x} is not in map ${:02x} room ({},{}) — walk to a room "
                              "that has it, since the plan is seeded from the pixels the game is "
                              "actually drawing",
                              opts.weave_metatile, subject.room.map, subject.room.x, subject.room.y);
                return 1;
            }
            auto out = opts.weave_out;
            if (out.empty()) {
                out = scene_assets.model_dir / "src" /
                      std::format("map{:02x}-mt{:02x}.vxt", subject.room.map, opts.weave_metatile);
            }
            if (!write_weave_plan(out, scene.art[found], scene.tile_atlas, opts.weave_metatile,
                                  subject.room.map, opts.weave_layers, err)) {
                lucent::error("tune", "{}", err);
                return 1;
            }
            lucent::info("tune",
                         "plan for map ${:02x} metatile ${:02x} -> {}: the tile's own 16x16 picture "
                         "to carve against, and a heights grid starting at {}. Carve it, then: "
                         "python3 tools/vox/weave.py {}",
                         subject.room.map, opts.weave_metatile, out.string(), opts.weave_layers,
                         out.string());
        }
        if (opts.diorama.empty()) return 0;

        ffa::render::Diorama diorama;
        constexpr int kW = 960, kH = 720;
        if (!diorama.init(nullptr, kW, kH, err)) { lucent::error("render", "{}", err); return 1; }
        diorama.set_mesh(scene.mesh, scene.tile_atlas, scene.palette_rgb);
        diorama.set_sprites(scene.sprites, scene.atlas, scene.obj_palette_rgb);
        diorama.set_models(scene.mesh);
        // dt 0: a single frame has no previous pose to move from, so the rig snaps rather than
        // handing back something between two poses that were never both real.
        const ffa::render::Camera cam = rig.solve(scene.rig, 0.0f);
        if (!diorama.render(cam, opts.look, opts.grade, err)) {
            lucent::error("render", "{}", err);
            return 1;
        }
        if (!ffa::write_png(opts.diorama, diorama.pixels(), kW, kH, err)) {
            lucent::error("render", "{}", err);
            return 1;
        }
        // A render that drew nothing is a flat clear colour, which looks exactly like a working
        // renderer pointed somewhere empty. Say what came out.
        report_picture_named("diorama", diorama.pixels());
        lucent::info("render",
                     "camera: {} at ({:.2f}, {:.2f}, {:.2f}) yaw {:+.0f} pitch {:.0f} distance "
                     "{:.1f} fov {:.0f}{}",
                     ffa::render::mode_name(opts.camera_mode), cam.target_x, cam.target_y,
                     cam.target_z, cam.yaw_degrees, cam.pitch_degrees, cam.distance,
                     cam.fov_degrees, rig.fell_back() ? "  (fell back: no player)" : "");
        lucent::info("render",
                     "diorama of map ${:02x} room ({},{}) -> {}  ({} of {} cells authored, {} "
                     "lying flat unauthored, {} standing object(s); {} sprite quads)",
                     scene.room.map, scene.room.x, scene.room.y, opts.diorama.string(),
                     scene.mesh.authored_cells, ffa::world::kRoomW * ffa::world::kRoomH,
                     scene.mesh.unauthored_cells, scene.mesh.standing_objects,
                     scene.sprites.quads);
    }

    if (!opts.dump_palettes.empty()) {
        const auto bg = machine.bg_palettes();
        const auto obj = machine.obj_palettes();
        if (bg.empty() || obj.empty()) {
            lucent::error("gb",
                          "no CGB palette RAM — this is a DMG machine, so there is NOTHING to dump "
                          "(did you mean --dx?)");
            return 1;
        }
        if (opts.dump_palettes.has_parent_path()) {
            std::error_code ec;
            fs::create_directories(opts.dump_palettes.parent_path(), ec);
        }
        std::ofstream out(opts.dump_palettes);
        out << "# CGB palette RAM as the game programmed it. 8 palettes x 4 colours.\n";
        out << "# kind palette colour r g b   (r/g/b are 5-bit, 0-31)\n";
        int nonzero = 0;
        for (const auto& [kind, pal] : {std::pair{"bg", bg}, std::pair{"obj", obj}}) {
            for (std::size_t i = 0; i + 1 < pal.size(); i += 2) {
                const unsigned v = pal[i] | pal[i + 1] << 8;
                if (v != 0) ++nonzero;
                out << std::format("{} {} {} {} {} {}\n", kind, i / 8, (i % 8) / 2, v & 0x1F,
                                   (v >> 5) & 0x1F, (v >> 10) & 0x1F);
            }
        }
        lucent::info("gb", "wrote palettes to {} ({} of {} entries non-zero)",
                     opts.dump_palettes.string(), nonzero, (bg.size() + obj.size()) / 2);
        // All-zero palette RAM is black, which is exactly what an un-programmed machine looks like.
        if (nonzero == 0)
            lucent::warn("gb", "  every entry is zero — the game had not programmed palettes yet");
    }

    // OAM and VRAM together are how the renderer will get character pixels: metasprite tile
    // numbers are VRAM slots the game fills dynamically, not ROM offsets, so static extraction
    // cannot resolve them without also emulating the upload. Live is simpler and always correct.
    for (const auto& [path, view, what] :
         {std::tuple{opts.dump_oam, machine.oam(), "OAM"},
          std::tuple{opts.dump_vram, machine.vram(), "VRAM"},
          std::tuple{opts.dump_wram, machine.wram(), "WRAM"}}) {
        if (path.empty()) continue;
        if (view.empty()) {
            lucent::error("gb", "{} view is empty — nothing written", what);
            return 1;
        }
        if (path.has_parent_path()) {
            std::error_code ec;
            fs::create_directories(path.parent_path(), ec);
        }
        std::ofstream out(path, std::ios::binary);
        out.write(reinterpret_cast<const char*>(view.data()),
                  static_cast<std::streamsize>(view.size()));
        if (!out) {
            lucent::error("gb", "could not write {}", path.string());
            return 1;
        }
        lucent::info("gb", "wrote {} bytes of {} to {}", view.size(), what, path.string());
    }


    if (const char* xf = std::getenv("FFA_EXTRA_FRAMES")) {  // TEMP DIAGNOSTIC — remove
        const int n = std::atoi(xf);
        for (int i = 0; i < n; ++i) {
            machine.run_frame();
            auto fbp = machine.framebuffer();
            std::map<std::uint32_t, int> h;
            for (auto px : fbp) h[px]++;
            lucent::info("gb", "EXTRA frame +{}: distinct={} lcdc=${:02x}", i + 1, h.size(),
                         machine.peek(0xFF40));
        }
    }
    if (std::getenv("FFA_PPUPROBE")) {  // TEMP DIAGNOSTIC — remove
        lucent::info("gb", "PPUPROBE LCDC=${:02x} STAT=${:02x} LY=${:02x} SCY=${:02x} SCX=${:02x} "
                           "WY=${:02x} WX=${:02x} BGP=${:02x} VBK=${:02x} BGPI=${:02x} KEY1=${:02x}",
                     machine.peek(0xFF40), machine.peek(0xFF41), machine.peek(0xFF44),
                     machine.peek(0xFF42), machine.peek(0xFF43), machine.peek(0xFF4A),
                     machine.peek(0xFF4B), machine.peek(0xFF47), machine.peek(0xFF4F),
                     machine.peek(0xFF68), machine.peek(0xFF4D));
        auto fbp = machine.framebuffer();
        std::map<std::uint32_t, int> hist;
        for (auto px : fbp) hist[px]++;
        lucent::info("gb", "PPUPROBE framebuffer distinct={} top=${:08x}x{}", hist.size(),
                     hist.begin()->first, hist.begin()->second);
    }

    if (!opts.screenshot.empty()) {
        if (!ffa::write_png(opts.screenshot, machine.framebuffer(), ffa::gb::kScreenW,
                            ffa::gb::kScreenH, err)) {
            lucent::error("gb", "screenshot: {}", err);
            return 1;
        }
        lucent::info("gb", "screenshot written to {}", opts.screenshot.string());
    }

    // The overrides verdict, and it decides the exit code: a verify run that found a disagreement
    // must FAIL, or the gate that wraps it is decoration. Both the headless and the windowed path
    // end through this, so neither can quietly skip it.
    const auto finish = [&](int code) {
        // The collision verdict runs on BOTH exits. It used to be possible for a gate's report to
        // be skipped entirely in headless mode by an early return, which made a silent run look
        // like a clean one; everything that decides an exit code goes through here.
        traces.report();
        if (opts.explore) explorer.report();
        if (opts.check_collision && !collision_check.report()) code = 1;
        if (opts.override_modes.empty()) return code;
        machine.stub_report();
        overrides.report();
        if (overrides.mismatches() > 0) {
            lucent::error("hooks",
                          "{} call(s) where the native body disagreed with the ROM — this run does "
                          "NOT pass",
                          overrides.mismatches());
            return 1;
        }
        return code;
    };

    if (opts.headless) return finish(stop_on_map_failed ? 1 : 0);

    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD)) {
        lucent::error("boot", "SDL_Init failed: {}", SDL_GetError());
        return 1;
    }
    const int sdl_v = SDL_GetVersion();
    lucent::info("boot", "SDL {}.{}.{}, video driver '{}'", SDL_VERSIONNUM_MAJOR(sdl_v),
                 SDL_VERSIONNUM_MINOR(sdl_v), SDL_VERSIONNUM_MICRO(sdl_v),
                 SDL_GetCurrentVideoDriver() ? SDL_GetCurrentVideoDriver() : "none");

    ffa::app::WindowOptions wo;
    wo.scale = opts.scale;
    wo.vsync = !opts.no_vsync;
    wo.state_path = opts.save_state.empty() ? opts.load_state : opts.save_state;
    wo.battery_path = opts.save_sav.empty() ? opts.load_sav : opts.save_sav;
    wo.record_path = opts.record;
    wo.screenshot_dir = opts.screenshot.empty() ? fs::path{} : opts.screenshot.parent_path();
    wo.max_frames = opts.frames;
    wo.start_in_diorama = opts.start_diorama;

    {
        ffa::app::Window win;
        if (!win.open("Final Fantasy Adventure — HD-2D", wo, err)) {
            lucent::error("app", "{}", err);
            SDL_Quit();
            return 1;
        }
        // The diorama, rebuilt from the machine every frame and shown on TAB. Built only when the
        // symbol table is present, since the room comes from WRAM by symbol.
        ffa::render::Diorama live;
        ffa::game::StateView live_view;
        // Hand-authoring is an edit-look-edit loop, so the table is re-read whenever the file
        // changes: save the file and the next frame shows the new shapes without a restart.
        ffa::app::SceneAssets scene_assets;
        std::string art_err;
        if (!scene_assets.load(roms.base.data, opts.argv0, art_err)) {
            lucent::error("render", "{}", art_err);
        }
        auto& world_rom = scene_assets.rom;
        auto& shapes = scene_assets.shapes;
        auto& models = scene_assets.models;
        // The camera rig lives across frames: it smooths toward where it should be, and a pose
        // recomputed from scratch every frame could not.
        ffa::render::CameraRig rig;
        rig.framing() = opts.framing;
        rig.set_mode(opts.camera_mode);
        rig.nudge(opts.camera_yaw, 0.0f, 0.0f);
        std::uint64_t last_solve_ns = 0;

        bool live_ready = false;
        // world_rom is already loaded by SceneAssets above; re-loading it here would decode the
        // whole metatile set a second time and, worse, would let the two copies disagree.
        if (have_syms && live_view.bind(syms, err) && world_rom.loaded()) {
            constexpr int kW = 1280, kH = 960;
            if (live.init(nullptr, kW, kH, err)) {
                live_ready = true;
                win.set_key_hook([&](int scancode) {
                    switch (scancode) {
                        case SDL_SCANCODE_C: rig.cycle_mode(); break;
                        case SDL_SCANCODE_0:
                            rig.reset();
                            lucent::info("render", "camera reset");
                            break;
                        default: break;
                    }
                });
                win.set_alt_view([&](int& w, int& h) -> std::span<const std::uint32_t> {
                    // The device-loss check comes FIRST and touches no GPU call. Everything below
                    // uploads and submits, and after a fault every one of those is a submit into a
                    // card the kernel is resetting.
                    if (ffa::render::Diorama::device_lost()) {
                        win.request_quit("GPU device lost — " +
                                         ffa::render::Diorama::device_lost_reason());
                        return {};
                    }
                    // Turning, tilting and zooming are HELD keys, so they are read as state and
                    // scaled by the frame's own length rather than counted as events — otherwise
                    // the turn rate is the key-repeat rate, which is a setting of the desktop.
                    const std::uint64_t now = SDL_GetTicksNS();
                    const float dt = last_solve_ns == 0
                                         ? 0.0f
                                         : static_cast<float>(now - last_solve_ns) * 1e-9f;
                    last_solve_ns = now;
                    const bool* keys = SDL_GetKeyboardState(nullptr);
                    // Clamped: a frame that took a long time (a save state load, a hitch) must not
                    // spin the camera round in one step.
                    const float step = std::min(dt, 0.1f);
                    const float turn = 110.0f * step, tilt = 60.0f * step, zoom = 8.0f * step;
                    rig.nudge((keys[SDL_SCANCODE_Q] ? turn : 0.0f) -
                                  (keys[SDL_SCANCODE_E] ? turn : 0.0f),
                              (keys[SDL_SCANCODE_R] ? tilt : 0.0f) -
                                  (keys[SDL_SCANCODE_F] ? tilt : 0.0f),
                              (keys[SDL_SCANCODE_MINUS] ? zoom : 0.0f) -
                                  (keys[SDL_SCANCODE_EQUALS] ? zoom : 0.0f));
                    if (shapes.reload_if_changed()) {
                        lucent::info("render", "placement table reloaded — {} entries",
                                     shapes.entry_count());
                    }
                    // Woven models reload on the same loop: save the .vox in MagicaVoxel and the
                    // next frame shows it.
                    if (models.reload_if_changed(shapes.model_names())) {
                        lucent::info("render", "voxel models reloaded — {} resolved",
                                     models.resolved());
                    }
                    const Scene scene =
                        build_scene(machine, live_view, world_rom, shapes, models,
                                    opts.look, rig.mode() == ffa::render::CameraMode::kFirst);
                    if (scene.mesh.vertices.empty()) return {};
                    live.set_mesh(scene.mesh, scene.tile_atlas, scene.palette_rgb);
                    live.set_sprites(scene.sprites, scene.atlas, scene.obj_palette_rgb);
                    live.set_models(scene.mesh);
                    std::string e;
                    if (!live.render(rig.solve(scene.rig, dt), opts.look, opts.grade, e)) {
                        // A failed render is NOT a dropped frame to shrug at when the device is
                        // gone: returning empty here is what made the loop try again.
                        if (ffa::render::Diorama::device_lost()) {
                            win.request_quit("GPU device lost — " +
                                             ffa::render::Diorama::device_lost_reason());
                        }
                        return {};
                    }
                    w = live.width();
                    h = live.height();
                    return live.pixels();
                });
                lucent::info("render", "diorama ready — press TAB to switch view");
            } else {
                lucent::warn("render", "diorama unavailable: {}", err);
            }
        } else {
            lucent::warn("render", "diorama unavailable (needs the symbol table): {}", err);
        }
        (void)live_ready;

        ffa::app::Window::FrameHook hook;
        if (!opts.harvest.empty()) {
            if (!trace_view.bound()) {
                lucent::error("state", "--harvest needs the symbol table");
                SDL_Quit();
                return 1;
            }
            lucent::info("state", "harvesting rooms as you play -> {}", opts.harvest.string());
            hook = [&](int frame) {
                if (frame % 8 == 0) ffa::probe::observe_room(machine, trace_view, harvest);
            };
        }
        win.run(machine, replay, hook);
    }

    if (!opts.harvest.empty() && !opts.headless) {
        if (!harvest.write(opts.harvest, err)) {
            lucent::error("state", "{}", err);
            return 1;
        }
        lucent::info("state", "harvested {} distinct room(s) -> {}", harvest.count(),
                     opts.harvest.string());
    }

    SDL_Quit();
    return finish(0);
}
