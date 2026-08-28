// Native AoM-world visual probe.
//
// This executable composes the guest-independent game session, imported world, and GPU renderer.
// It deliberately has no fallback geometry: a missing private cache or invalid authored spawn is a
// hard failure, because an empty or invented picture cannot validate the native world path.
#include <SDL3/SDL.h>

#include <charconv>
#include <filesystem>
#include <format>
#include <optional>
#include <string>
#include <string_view>

#include "app/native_game_session.h"
#include "app/native_player_presentation.h"
#include "app/native_world_window.h"
#include "core/png.h"
#include "core/rom_source.h"
#include "lucent/log.h"
#include "render/diorama.h"
#include "world/aom_world_geometry.h"
#include "world/aom_world_render_mesh.h"

namespace {

struct Options {
    std::filesystem::path world;
    std::filesystem::path output;
    std::filesystem::path rom;
    std::string move;
    float x          = 0.0f;
    float z          = 0.0f;
    float max_y      = 0.0f;
    int radius       = 1;
    int width        = 1024;
    int height       = 576;
    int ticks        = 0;
    int frames       = 0;
    bool play        = false;
    bool vsync       = true;
    bool have_world  = false;
    bool have_output = false;
    bool have_x      = false;
    bool have_z      = false;
    bool have_max_y  = false;
};

template <typename T> bool parse_number(std::string_view text, T& value) {
    const char* begin = text.data();
    const char* end   = begin + text.size();
    const auto result = std::from_chars(begin, end, value);
    return result.ec == std::errc{} && result.ptr == end;
}

std::optional<Options> parse_options(int argc, char** argv, std::string& error) {
    Options options;
    for (int i = 1; i < argc; ++i) {
        const std::string_view argument = argv[i];
        if (argument == "--play") {
            options.play = true;
            continue;
        }
        if (argument == "--no-vsync") {
            options.vsync = false;
            continue;
        }
        if (i + 1 >= argc) {
            error = std::format("{} needs a value", argument);
            return std::nullopt;
        }
        const std::string_view value = argv[++i];
        if (argument == "--world") {
            options.world      = value;
            options.have_world = true;
        } else if (argument == "--out") {
            options.output      = value;
            options.have_output = true;
        } else if (argument == "--rom") {
            options.rom = value;
        } else if (argument == "--move") {
            options.move = value;
            if (options.move != "right" && options.move != "left" && options.move != "up" && options.move != "down") {
                error = std::format("invalid --move value: {}", value);
            }
        } else if (argument == "--ticks") {
            if (!parse_number(value, options.ticks) || options.ticks < 0) {
                error = std::format("invalid --ticks value: {}", value);
            }
        } else if (argument == "--frames") {
            if (!parse_number(value, options.frames) || options.frames < 0) {
                error = std::format("invalid --frames value: {}", value);
            }
        } else if (argument == "--x") {
            options.have_x = parse_number(value, options.x);
            if (!options.have_x) error = std::format("invalid --x value: {}", value);
        } else if (argument == "--z") {
            options.have_z = parse_number(value, options.z);
            if (!options.have_z) error = std::format("invalid --z value: {}", value);
        } else if (argument == "--max-y") {
            options.have_max_y = parse_number(value, options.max_y);
            if (!options.have_max_y) error = std::format("invalid --max-y value: {}", value);
        } else if (argument == "--radius") {
            if (!parse_number(value, options.radius) || options.radius < 0) {
                error = std::format("invalid --radius value: {}", value);
            }
        } else if (argument == "--width") {
            if (!parse_number(value, options.width) || options.width <= 0) {
                error = std::format("invalid --width value: {}", value);
            }
        } else if (argument == "--height") {
            if (!parse_number(value, options.height) || options.height <= 0) {
                error = std::format("invalid --height value: {}", value);
            }
        } else {
            error = std::format("unknown option: {}", argument);
        }
        if (!error.empty()) return std::nullopt;
    }
    if (!options.have_world || (!options.play && !options.have_output) || !options.have_x || !options.have_z ||
        !options.have_max_y) {
        error = "usage: ffa-native-world --world CACHE (--out PNG | --play) --x X --z Z --max-y Y [--rom ROM] "
                "[--move right|left|up|down --ticks N] [--radius N] [--width N] [--height N] "
                "[--frames N] [--no-vsync]";
        return std::nullopt;
    }
    if (!options.play && options.frames != 0) {
        error = "--frames requires --play";
        return std::nullopt;
    }
    if ((options.move.empty() && options.ticks != 0) || (!options.move.empty() && options.ticks == 0)) {
        error = "--move and a positive --ticks value must be supplied together";
        return std::nullopt;
    }
    return options;
}

int run_native_world(const Options& options) {
    ffa::load_dotenv(std::filesystem::current_path() / ".env");
    const ffa::RomLoadResult loaded = ffa::load_roms(std::filesystem::current_path(), options.rom);
    for (const ffa::SearchStep& step : loaded.searched) {
        lucent::info("boot", "  {} {} [{}]", step.origin, step.path.empty() ? "-" : step.path.string(), step.outcome);
    }
    if (!loaded.ok) {
        lucent::error("boot", "{}", loaded.error);
        return 2;
    }

    const ffa::world::AomWorldGeometry world = ffa::world::AomWorldGeometry::load(options.world);
    std::optional<ffa::app::NativeGameSession> session =
        ffa::app::NativeGameSession::spawn(world, options.x, options.z, options.max_y);
    if (!session) {
        lucent::error("render", "native spawn ({:.3f}, {:.3f}) has no floor below {:.3f}", options.x, options.z,
                      options.max_y);
        return 2;
    }
    ffa::game::NativeActions actions;
    actions.right = options.move == "right";
    actions.left  = options.move == "left";
    actions.up    = options.move == "up";
    actions.down  = options.move == "down";
    if (!options.play) {
        for (int tick = 0; tick < options.ticks; ++tick) session->tick(actions);
    }
    const std::optional<ffa::app::NativeSessionSnapshot> snapshot = session->snapshot();
    if (!snapshot) {
        lucent::error("render", "native spawn is outside the imported room grid");
        return 2;
    }

    std::string error;
    ffa::app::NativePlayerPresentation player_presentation;
    if (!ffa::app::NativePlayerPresentation::create(loaded.roms->base.data, player_presentation, error)) {
        lucent::error("render", "could not load FFA player art: {}", error);
        return 2;
    }
    if (options.play) {
        ffa::app::NativeWorldWindow window;
        const ffa::app::NativeWorldWindowOptions window_options{
            .width            = options.width,
            .height           = options.height,
            .radius           = options.radius,
            .max_frames       = options.frames,
            .vsync            = options.vsync,
            .scripted_actions = actions,
            .scripted_ticks   = options.ticks,
        };
        if (!window.open(window_options, error) || !window.run(world, *session, player_presentation, error)) {
            lucent::error("app", "native world window failed: {}", error);
            return 2;
        }
        return 0;
    }

    const ffa::world::AomSurfacePalette palette{
        .floor = {0.47f, 0.49f, 0.39f},
        .wall  = {0.20f, 0.22f, 0.20f},
    };
    const ffa::world::AomWorldRenderMesh render_mesh =
        ffa::world::build_aom_world_render_mesh(world, snapshot->room_x, snapshot->room_y, options.radius, palette);
    const std::optional<ffa::world::SpriteBatch> player = player_presentation.build(snapshot->player, error);
    if (!player) {
        lucent::error("render", "could not build FFA player pose: {}", error);
        return 2;
    }
    ffa::render::Diorama diorama;
    if (!diorama.init(nullptr, options.width, options.height, error)) {
        lucent::error("render", "native world renderer initialization failed: {}", error);
        return 2;
    }
    diorama.set_models(render_mesh.mesh);
    diorama.set_sprites(*player, player_presentation.atlas(), player_presentation.revision(),
                        player_presentation.palette());

    ffa::render::Camera camera;
    camera.pitch_degrees = 52.0f;
    camera.distance      = 16.0f + static_cast<float>(options.radius) * 10.0f;
    camera.fov_degrees   = 42.0f;
    camera.target_x      = snapshot->player.position.x;
    camera.target_y      = snapshot->player.position.y;
    camera.target_z      = snapshot->player.position.z;
    if (!diorama.render(camera, error)) {
        lucent::error("render", "native world render failed: {}", error);
        return 2;
    }

    if (!options.output.parent_path().empty()) { std::filesystem::create_directories(options.output.parent_path()); }
    if (!ffa::write_png(options.output, diorama.pixels(), options.width, options.height, error)) {
        lucent::error("render", "could not write {}: {}", options.output.string(), error);
        return 2;
    }
    lucent::info("render",
                 "native AoM world: map {} room ({}, {}), tick {}, player ({:.4f}, {:.4f}, {:.4f}), "
                 "{} rooms, {} exact triangles -> {}",
                 snapshot->map, snapshot->room_x, snapshot->room_y, snapshot->tick, snapshot->player.position.x,
                 snapshot->player.position.y, snapshot->player.position.z, render_mesh.rooms,
                 render_mesh.source_triangles, options.output.string());
    return 0;
}

} // namespace

int main(int argc, char** argv) {
    std::string error;
    const std::optional<Options> options = parse_options(argc, argv, error);
    if (!options) {
        lucent::error("boot", "{}", error);
        return 2;
    }
    try {
        return run_native_world(*options);
    } catch (const std::exception& exception) {
        lucent::error("boot", "native world probe failed: {}", exception.what());
        return 2;
    }
}
