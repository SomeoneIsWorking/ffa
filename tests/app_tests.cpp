// Input-log tests.
//
// The log is meant to be a REPRODUCIBLE fixture, so the properties that matter are: a replay
// returns exactly what was recorded, a round-trip through disk changes nothing, and a log that
// cannot be trusted is rejected rather than replayed as "no buttons pressed" — which looks
// identical to a recording of someone standing still.

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <print>
#include <string>

#include "app/connected_world.h"
#include "app/gameplay_runtime.h"
#include "app/input_log.h"
#include "app/live_geometry_cache.h"
#include "app/live_scene.h"
#include "app/native_obj_atlas.h"
#include "app/native_renderer_state.h"
#include "app/scene_assets.h"
#include "app/window.h"

namespace {

int g_checks = 0, g_failures = 0;

void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) {
        ++g_failures;
        std::println("FAIL  {}", what);
    }
}

std::filesystem::path test_path(std::string_view name) {
    const auto directory = std::filesystem::current_path() / "scratch" / "tests";
    std::filesystem::create_directories(directory);
    return directory / name;
}

void test_record_and_query() {
    ffa::app::InputLog log;
    log.record(0, 0x00);
    log.record(1, 0x00); // unchanged — must not add an entry
    log.record(2, 0x80); // start
    log.record(3, 0x80); // unchanged
    log.record(9, 0x00);

    check(log.entries() == 3, "only changes are stored");
    check(log.at(0) == 0x00, "frame 0 reads the first state");
    check(log.at(1) == 0x00, "a frame between changes holds the previous state");
    check(log.at(2) == 0x80, "the change frame reads the new state");
    check(log.at(5) == 0x80, "the state persists until the next change");
    check(log.at(9) == 0x00, "the last change applies");
    check(log.at(10000) == 0x00, "a frame past the end holds the final state rather than reading garbage");
    check(log.last_frame() == 9, "last_frame reports the final change");
}

void test_round_trip() {
    ffa::app::InputLog log;
    log.record(0, 0x00);
    log.record(30, 0x10);
    log.record(34, 0x00);
    log.record(120, 0x81);

    const auto path = test_path("ffa_input_roundtrip.log");
    std::string err;
    check(log.save(path, err), "a log saves");

    ffa::app::InputLog loaded;
    check(loaded.load(path, err), "a saved log loads");
    check(loaded.entries() == log.entries(), "the same number of changes survive");
    bool identical = true;
    for (int f = 0; f <= 200; ++f) {
        if (loaded.at(f) != log.at(f)) identical = false;
    }
    check(identical, "every frame in 0..200 replays identically after a round trip");
    std::filesystem::remove(path);
}

void test_rejections() {
    ffa::app::InputLog log;
    std::string err;

    check(!log.load("/nonexistent/input.log", err), "a missing log is an error");

    const auto empty = test_path("ffa_input_empty.log");
    std::ofstream(empty) << "# only comments\n# and nothing else\n";
    check(!log.load(empty, err), "a log with no entries is an error, not a silent empty replay");
    check(err.find("no usable input entries") != std::string::npos, "the error says the log had no entries");

    const auto garbage = test_path("ffa_input_garbage.log");
    std::ofstream(garbage) << "hello\nworld\n";
    check(!log.load(garbage, err), "an unparsable log is an error");

    // Out-of-order frames would break the binary search in at(), silently returning wrong input.
    const auto unsorted = test_path("ffa_input_unsorted.log");
    std::ofstream(unsorted) << "0 00\n100 10\n50 20\n";
    check(!log.load(unsorted, err), "frames out of order are rejected");
    check(err.find("ascending") != std::string::npos, "the error names the ordering problem");

    std::filesystem::remove(empty);
    std::filesystem::remove(garbage);
    std::filesystem::remove(unsorted);
}

void test_live_geometry_cache() {
    using ffa::app::LiveGeometryCache;
    using ffa::world::CellArt;
    using ffa::world::RoomMesh;

    ffa::game::Room room;
    room.map      = 3;
    room.x        = 4;
    room.y        = 5;
    room.tiles[7] = 0x51;
    std::vector<CellArt> art(ffa::game::kRoomW * ffa::game::kRoomH);
    art[2].sub[1].tile         = 17;
    std::vector<float> palette = {0.1f, 0.2f, 0.3f};
    auto mesh                  = std::make_shared<RoomMesh>();
    mesh->authored_cells       = 9;

    LiveGeometryCache cache;
    check(!cache.find(room, art, palette, 0.34f), "an empty geometry cache misses");
    cache.store(mesh, room, art, palette, 0.34f);
    check(cache.find(room, art, palette, 0.34f) == mesh, "identical geometry inputs reuse the mesh");

    auto changed_room = room;
    changed_room.tiles[7] ^= 1;
    check(!cache.find(changed_room, art, palette, 0.34f), "a changed room tile invalidates geometry");
    auto changed_art             = art;
    changed_art[2].sub[1].flip_x = true;
    check(!cache.find(room, changed_art, palette, 0.34f), "changed live cell art invalidates geometry");
    check(cache.find(room, art, palette, 0.34f) == mesh,
          "tile pixels are not a geometry input; the active texture owns that lifetime");
    auto changed_palette = palette;
    changed_palette[0]   = 0.9f;
    check(!cache.find(room, art, changed_palette, 0.34f), "changed DX colours invalidate baked model colours");
    check(!cache.find(room, art, palette, 0.5f), "changed baked occlusion invalidates geometry");
    cache.clear();
    check(!cache.find(room, art, palette, 0.34f), "clearing the geometry cache drops its mesh");
}

void test_default_window_extent() {
    const auto normal = ffa::app::default_window_extent(4);
    check(normal.width == 1024 && normal.height == 576,
          "the default shipping window is true 16:9 at the historical vertical scale");
    check(normal.width * 9 == normal.height * 16, "the default window has an exact 16:9 aspect ratio");

    const auto minimum = ffa::app::default_window_extent(0);
    check(minimum.width == 256 && minimum.height == 144,
          "a non-positive scale is clamped to one without losing widescreen composition");
}

void test_native_obj_tile_presentation() {
    ffa::app::NativeObjTilePresentation state;

    check(state.observe_player_tile(0xFF, 0x20), "an aligned $ff player tile event is accepted");
    check(!state.suppressed(2), "a game-logic blank event does not alter the currently presented atlas");
    check(state.present() && state.suppressed(2),
          "the destination named by the $ff event becomes suppressed at VBlank presentation");
    const auto committed = state.checkpoint();
    check(!committed.pending_tiles.any() && !committed.pending_suppressed.any(),
          "VBlank commit leaves no stale pending suppression in checkpoint state");
    check(!state.suppressed(0) && !state.suppressed(1) && !state.suppressed(3),
          "suppression is destination-tile state, not a whole-player rendering special case");

    check(state.observe_player_tile(0x12, 0x20) && state.observe_player_tile(0xFF, 0x30),
          "nonblank and blank requests can be pending together");
    check(state.suppressed(2) && !state.suppressed(3),
          "pending replacement events leave the prior presentation intact");
    const auto pending = state.checkpoint();
    ffa::app::NativeObjTilePresentation restored;
    restored.restore_checkpoint(pending);
    check(restored.suppressed(2) && !restored.suppressed(3),
          "checkpoint restore keeps pending player-tile events behind the presentation boundary");
    check(restored.present() && !restored.suppressed(2) && restored.suppressed(3),
          "the restored pending events commit atomically at the next VBlank");
    check(state.present() && !state.suppressed(2) && state.suppressed(3),
          "the original pending events commit through the same owner path");

    check(!state.observe_player_tile(0xFF, 0x31), "a destination that is not tile-aligned is rejected");
    check(!state.present(), "a rejected event cannot silently change presentation state");
    state.reset();
    check(!state.suppressed(2) && !state.suppressed(3), "reset discards both presented and pending suppression");
}

void test_connected_room_bounds() {
    const auto middle = ffa::app::connected_room_bounds(16, 16, 5, 6);
    check(middle.min_x == 3 && middle.max_x == 7 && middle.min_y == 4 && middle.max_y == 8 && middle.count() == 25,
          "the connected-world stream covers a five-by-five neighborhood away from map edges");

    const auto corner = ffa::app::connected_room_bounds(16, 16, 0, 0);
    check(corner.min_x == 0 && corner.max_x == 2 && corner.min_y == 0 && corner.max_y == 2 && corner.count() == 9,
          "the connected-world stream clips to map bounds without inventing rooms");

    const auto small = ffa::app::connected_room_bounds(4, 2, 1, 1);
    check(small.count() == 8, "a small map is streamed in full rather than padded with empty screens");

    ffa::world::RomData unloaded;
    check(!ffa::app::room_is_in_map(unloaded, -1, 0, 0) &&
              !ffa::app::room_is_in_map(unloaded, ffa::world::kMapCount, 0, 0),
          "non-map presentation registers are refused before indexing the ROM map table");
}

void test_gameplay_runtime() {
    using ffa::app::GameplayMode;
    using ffa::app::GameplayRuntime;
    using ffa::app::GameplayStep;

    GameplayMode parsed{};
    check(ffa::app::parse_gameplay_mode("vanilla", parsed) && parsed == GameplayMode::kVanilla,
          "the vanilla gameplay mode parses explicitly");
    check(ffa::app::parse_gameplay_mode("enhanced", parsed) && parsed == GameplayMode::kEnhanced,
          "the enhanced gameplay mode parses explicitly");
    check(!ffa::app::parse_gameplay_mode("diorama", parsed), "a renderer name is not accepted as a gameplay mode");

    std::vector<std::uint8_t> states = {0x00, 0x08, 0x08, 0x09, 0x00};
    std::size_t frame                = 0;
    const auto run_frame             = [&] { ++frame; };
    const auto read_state            = [&] { return states.at(frame); };
    GameplayStep step;
    std::string error;

    GameplayRuntime enhanced(GameplayMode::kEnhanced);
    check(enhanced.advance(run_frame, read_state, step, error), "enhanced gameplay completes a room crossing");
    check(step.crossed_room && step.guest_frames == 4 && frame == 4,
          "enhanced gameplay presents no intermediate room-scroll states");

    frame = 0;
    GameplayRuntime vanilla(GameplayMode::kVanilla);
    check(vanilla.advance(run_frame, read_state, step, error), "vanilla gameplay advances normally");
    check(!step.crossed_room && step.guest_frames == 1 && frame == 1,
          "vanilla gameplay presents the first room-scroll frame instead of compressing it");
}

void test_native_renderer_bootstrap_scope() {
    ffa::game::Snapshot snapshot;
    check(ffa::app::NativeRendererState::bootstrap_scope(snapshot) == ffa::app::NativeObjBootstrapScope::kBootOnly,
          "fresh boot seeds only fixed boot OBJ tiles instead of interpreting leftover gameplay WRAM");

    auto& player         = snapshot.entities[ffa::game::kPlayerSlot];
    player.guest_written = true; // initObjects (bank00:$0bd1) has reached this slot
    player.raw_facing    = ffa::game::kSouth;
    player.collision     = ffa::game::kPlayerCollisionByte;
    player.x             = 80;
    player.y             = 72;
    check(ffa::app::NativeRendererState::bootstrap_scope(snapshot) ==
              ffa::app::NativeObjBootstrapScope::kPresentedOwners,
          "an on-screen ROM-identified player enables semantic player and NPC bootstrap");

    player.x = 248;
    player.y = 0;
    check(ffa::app::NativeRendererState::bootstrap_scope(snapshot) == ffa::app::NativeObjBootstrapScope::kBootOnly,
          "a parked player slot does not license gameplay cache reconstruction");
}

void test_dmg_actor_oracle_attributes() {
    check(ffa::app::normalize_dmg_oam_attribute(0x00) == 0x00, "DMG OBP0 maps to native palette index zero");
    check(ffa::app::normalize_dmg_oam_attribute(0x10) == 0x01,
          "DMG OBP1 hardware bit maps to native palette index one");
    check(ffa::app::normalize_dmg_oam_attribute(0xF0) == 0xE1,
          "DMG oracle normalization preserves flip/priority bits while translating OBP1");
}

void test_scene_asset_model_names() {
    ffa::app::SceneAssets assets;
    std::string error;
    check(assets.rooms.load("data/diorama/rooms", error), "the room scene fixture loads for asset-name resolution");

    const auto names = assets.required_model_names();
    const auto has   = [&](std::string_view name) { return std::ranges::find(names, name) != names.end(); };
    check(has("castle_keep"), "exact-room models are retained in the shared asset-name set");
    check(has("conifer") && has("bush") && has("fence"),
          "pattern-only models are retained in the same set used by live reload");
}

void test_live_rig_input() {
    ffa::world::SpriteBatch sprites;
    sprites.player_found = true;
    sprites.player_x     = 72.5f;
    sprites.player_y     = 4.0f;
    sprites.player_z     = 43.5f;
    const auto input     = ffa::app::make_live_rig_input(sprites, ffa::game::kEast, 75.0f, 44.0f, 0);
    check(input.have_player && input.player_x == 72.5f && input.player_y == 4.0f && input.player_z == 43.5f,
          "the live scene gives the camera the complete terrain-projected player anchor");
    check(input.facing_known && input.facing_yaw == -90.0f && input.room_center_x == 75.0f &&
              input.room_center_z == 44.0f && input.map_key == 0,
          "the shared rig handoff retains facing and connected-world framing");
}

} // namespace

int main() {
    test_record_and_query();
    test_round_trip();
    test_rejections();
    test_live_geometry_cache();
    test_default_window_extent();
    test_native_obj_tile_presentation();
    test_connected_room_bounds();
    test_gameplay_runtime();
    test_native_renderer_bootstrap_scope();
    test_dmg_actor_oracle_attributes();
    test_scene_asset_model_names();
    test_live_rig_input();
    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
