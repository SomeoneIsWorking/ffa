#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <print>
#include <span>
#include <string>
#include <string_view>
#include <vector>

#include "app/native_renderer_checkpoint.h"

namespace {

int g_checks = 0, g_failures = 0;

void check(bool condition, std::string_view what) {
    ++g_checks;
    if (!condition) {
        ++g_failures;
        std::println("FAIL  {}", what);
    }
}

std::filesystem::path test_path(std::string_view name) {
    const auto directory = std::filesystem::current_path() / "scratch" / "tests";
    std::filesystem::create_directories(directory);
    return directory / name;
}

void write_bytes(const std::filesystem::path& path, std::span<const std::uint8_t> bytes) {
    std::ofstream output(path, std::ios::binary | std::ios::trunc);
    output.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
}

std::vector<std::uint8_t> read_bytes(const std::filesystem::path& path) {
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    const std::streamsize size = input.tellg();
    std::vector<std::uint8_t> result(static_cast<std::size_t>(size));
    input.seekg(0);
    input.read(reinterpret_cast<char*>(result.data()), size);
    return result;
}

ffa::app::NativeRendererPresentationCheckpoint example_checkpoint() {
    using namespace ffa::app;
    NativeRendererPresentationCheckpoint checkpoint;
    NativeObjTile& tile            = checkpoint.atlas.tiles[3];
    tile.valid                     = true;
    tile.provenance.source         = NativeObjSource::kRomQueue;
    tile.provenance.source_bank    = 9;
    tile.provenance.source_address = 0x4560;
    tile.provenance.presentation   = 1;
    tile.provenance.semantic_owner = "projectile type $12";
    for (std::size_t i = 0; i < tile.raw.size(); ++i) tile.raw[i] = static_cast<std::uint8_t>(i * 7 + 1);

    NativeObjAtlasCounters& counters   = checkpoint.atlas.counters;
    counters.vblank_entries            = 1;
    counters.continuations             = 2;
    counters.records_snapshotted       = 10;
    counters.records_consumed          = 7;
    counters.rom_records               = 6;
    counters.wram_records              = 4;
    counters.object_tiles_committed    = 5;
    counters.non_object_tiles_ignored  = 2;
    counters.bootstrap_tiles           = 9;
    counters.empty_drains              = 10;
    counters.busy_drains               = 11;
    counters.invariant_errors          = 0;
    counters.player_tile_events        = 13;
    counters.player_suppression_events = 14;
    counters.suppression_presentations = 15;
    checkpoint.atlas.presentation      = 14;
    checkpoint.atlas.tile_presentation.suppressed.set(2);
    checkpoint.atlas.tile_presentation.pending_tiles.set(5);
    checkpoint.atlas.tile_presentation.pending_suppressed.set(5);
    checkpoint.atlas.pending_drain.valid        = true;
    checkpoint.atlas.pending_drain.count        = 2;
    NativeObjQueueRecordCheckpoint& rom_record  = checkpoint.atlas.pending_drain.records[0];
    rom_record.source_bank                      = 9;
    rom_record.destination                      = 0x8240;
    rom_record.source_address                   = 0x4560;
    rom_record.source_bytes                     = tile.raw;
    rom_record.source                           = NativeObjSource::kRomQueue;
    NativeObjQueueRecordCheckpoint& wram_record = checkpoint.atlas.pending_drain.records[1];
    wram_record.source_bank                     = 1;
    wram_record.destination                     = 0x9120;
    wram_record.source_address                  = 0xC100;
    for (std::size_t i = 0; i < wram_record.source_bytes.size(); ++i)
        wram_record.source_bytes[i] = static_cast<std::uint8_t>(0xF0 - i);
    wram_record.source = NativeObjSource::kWramQueue;

    checkpoint.palette.version = ffa::app::kNativeObjPaletteCheckpointVersion;
    for (std::size_t i = 0; i < checkpoint.palette.bytes.size(); ++i)
        checkpoint.palette.bytes[i] = static_cast<std::uint8_t>(i * 3 + 2);
    checkpoint.palette.known_mask = 0xFEDCBA9876543210ULL;
    checkpoint.palette.revision   = 0x1020304050607080ULL;
    for (std::size_t i = 0; i < checkpoint.palette.raster_leading_bytes.size(); ++i)
        checkpoint.palette.raster_leading_bytes[i] = static_cast<std::uint8_t>(i * 5 + 4);
    checkpoint.palette.raster_leading_known_mask = 0x0000ABCDEF123456ULL;
    for (std::size_t transition = 0; transition < checkpoint.palette.raster_transition_bytes.size(); ++transition) {
        for (std::size_t i = 0; i < checkpoint.palette.raster_transition_bytes[transition].size(); ++i)
            checkpoint.palette.raster_transition_bytes[transition][i] = static_cast<std::uint8_t>(transition * 16 + i);
        checkpoint.palette.raster_transition_known_masks[transition] = 0x0000FFFFFFFFFFFFULL - transition;
        checkpoint.palette.raster_transition_scanlines[transition]   = static_cast<std::uint8_t>(24 + transition * 7);
    }
    checkpoint.palette.raster_transition_count = 3;
    checkpoint.palette.raster_active           = true;

    NativeActorSelectionCheckpoint& actor   = checkpoint.actors.selections[4];
    actor.metasprite                        = 0x5123;
    actor.tile_left                         = 0x24;
    actor.tile_right                        = 0x26;
    actor.attr                              = 0x60;
    actor.attr_left                         = 0x63;
    actor.attr_right                        = 0x65;
    actor.bank                              = 3;
    actor.entry                             = 7;
    actor.valid                             = true;
    actor.observed                          = true;
    actor.attrs_valid                       = true;
    checkpoint.actors.pending_selections[7] = actor;
    checkpoint.actors.pending_slots.set(7);
    checkpoint.actors.inflight_selection = actor;
    checkpoint.actors.inflight_slot      = 4;
    checkpoint.actors.calls              = 0x123456789ABCDEF0ULL;
    return checkpoint;
}

bool counters_equal(const ffa::app::NativeObjAtlasCounters& lhs, const ffa::app::NativeObjAtlasCounters& rhs) {
    return lhs.vblank_entries == rhs.vblank_entries && lhs.continuations == rhs.continuations &&
           lhs.records_snapshotted == rhs.records_snapshotted && lhs.records_consumed == rhs.records_consumed &&
           lhs.rom_records == rhs.rom_records && lhs.wram_records == rhs.wram_records &&
           lhs.object_tiles_committed == rhs.object_tiles_committed &&
           lhs.non_object_tiles_ignored == rhs.non_object_tiles_ignored && lhs.bootstrap_tiles == rhs.bootstrap_tiles &&
           lhs.empty_drains == rhs.empty_drains && lhs.busy_drains == rhs.busy_drains &&
           lhs.invariant_errors == rhs.invariant_errors && lhs.player_tile_events == rhs.player_tile_events &&
           lhs.player_suppression_events == rhs.player_suppression_events &&
           lhs.suppression_presentations == rhs.suppression_presentations;
}

bool checkpoints_equal(const ffa::app::NativeRendererPresentationCheckpoint& lhs,
                       const ffa::app::NativeRendererPresentationCheckpoint& rhs) {
    for (std::size_t i = 0; i < lhs.atlas.tiles.size(); ++i) {
        const auto& a = lhs.atlas.tiles[i];
        const auto& b = rhs.atlas.tiles[i];
        if (a.raw != b.raw || a.valid != b.valid || a.provenance.source != b.provenance.source ||
            a.provenance.source_bank != b.provenance.source_bank ||
            a.provenance.source_address != b.provenance.source_address ||
            a.provenance.presentation != b.provenance.presentation ||
            a.provenance.semantic_owner != b.provenance.semantic_owner)
            return false;
    }
    return counters_equal(lhs.atlas.counters, rhs.atlas.counters) &&
           lhs.atlas.tile_presentation.pending_suppressed == rhs.atlas.tile_presentation.pending_suppressed &&
           lhs.atlas.tile_presentation.pending_tiles == rhs.atlas.tile_presentation.pending_tiles &&
           lhs.atlas.tile_presentation.suppressed == rhs.atlas.tile_presentation.suppressed &&
           lhs.atlas.pending_drain == rhs.atlas.pending_drain && lhs.atlas.presentation == rhs.atlas.presentation &&
           lhs.palette.version == rhs.palette.version && lhs.palette.bytes == rhs.palette.bytes &&
           lhs.palette.known_mask == rhs.palette.known_mask && lhs.palette.revision == rhs.palette.revision &&
           lhs.palette.raster_leading_bytes == rhs.palette.raster_leading_bytes &&
           lhs.palette.raster_leading_known_mask == rhs.palette.raster_leading_known_mask &&
           lhs.palette.raster_transition_bytes == rhs.palette.raster_transition_bytes &&
           lhs.palette.raster_transition_known_masks == rhs.palette.raster_transition_known_masks &&
           lhs.palette.raster_transition_scanlines == rhs.palette.raster_transition_scanlines &&
           lhs.palette.raster_transition_count == rhs.palette.raster_transition_count &&
           lhs.palette.raster_active == rhs.palette.raster_active && lhs.actors.selections == rhs.actors.selections &&
           lhs.actors.pending_selections == rhs.actors.pending_selections &&
           lhs.actors.pending_slots == rhs.actors.pending_slots &&
           lhs.actors.inflight_selection == rhs.actors.inflight_selection &&
           lhs.actors.inflight_slot == rhs.actors.inflight_slot && lhs.actors.calls == rhs.actors.calls;
}

void remove_checkpoint_files(const std::filesystem::path& state_path) {
    std::error_code ignored;
    std::filesystem::remove(state_path, ignored);
    std::filesystem::remove(ffa::app::NativeRendererCheckpointStore::sidecar_path(state_path), ignored);
    auto temporary = ffa::app::NativeRendererCheckpointStore::sidecar_path(state_path);
    temporary += ".tmp";
    std::filesystem::remove(temporary, ignored);
}

void test_round_trip_and_identity_rejections() {
    using ffa::app::NativeRendererCheckpointStore;
    const std::filesystem::path state_path = test_path("native_renderer_roundtrip.state");
    remove_checkpoint_files(state_path);
    const std::vector<std::uint8_t> state{0x52, 0x33, 0xA1, 0x99, 0x07};
    std::vector<std::uint8_t> rom(0x4000);
    for (std::size_t i = 0; i < rom.size(); ++i) rom[i] = static_cast<std::uint8_t>(i * 13 + 5);
    write_bytes(state_path, state);

    const auto expected = example_checkpoint();
    NativeRendererCheckpointStore store;
    std::string error;
    check(store.write(state_path, rom, expected, error), "native renderer sidecar writes");
    check(NativeRendererCheckpointStore::sidecar_path(state_path).filename() ==
              "native_renderer_roundtrip.state.ffa-native",
          "sidecar name is derived from the exact SameBoy state path");

    ffa::app::NativeRendererPresentationCheckpoint loaded;
    check(store.read(state_path, rom, loaded, error), "matching state and ROM load the native sidecar");
    check(checkpoints_equal(expected, loaded),
          "committed and pending atlas, palette, and actor fields survive the round trip");

    auto impossible_pending_source                                  = expected;
    impossible_pending_source.atlas.pending_drain.records[0].source = ffa::app::NativeObjSource::kPlayerBootstrap;
    check(store.write(state_path, rom, impossible_pending_source, error),
          "the wire writer can encode a mutation for the pending-source refusal control");
    error.clear();
    check(!store.read(state_path, rom, loaded, error), "an impossible pending-drain source is rejected");
    check(error.find("malformed pending OBJ record 0") != std::string::npos,
          "the pending-record mutation names the structural failure");

    auto oversized_pending                      = expected;
    oversized_pending.atlas.pending_drain.count = 129;
    error.clear();
    check(!store.write(state_path, rom, oversized_pending, error), "an oversized pending drain is refused");
    check(error.find("129 records, maximum is 128") != std::string::npos,
          "the pending-drain bound is reported explicitly");
    check(store.write(state_path, rom, expected, error), "the current sidecar is restored after pending refusals");

    auto old_version = read_bytes(NativeRendererCheckpointStore::sidecar_path(state_path));
    old_version[8]   = 1;
    old_version[9] = old_version[10] = old_version[11] = 0;
    write_bytes(NativeRendererCheckpointStore::sidecar_path(state_path), old_version);
    error.clear();
    check(!store.read(state_path, rom, loaded, error), "an atlas-and-actor-only version 1 sidecar is rejected");
    check(error.find("version 1, expected 2") != std::string::npos,
          "the obsolete aggregate schema reports a version mismatch");
    check(store.write(state_path, rom, expected, error), "the current sidecar is restored after the version check");

    auto replacement = expected;
    replacement.actors.calls += 1;
    check(store.write(state_path, rom, replacement, error), "a later save atomically replaces an existing sidecar");
    check(store.read(state_path, rom, loaded, error) && checkpoints_equal(replacement, loaded),
          "replacement sidecar is the complete newer native snapshot");

    auto changed_state = state;
    changed_state[2] ^= 0x80;
    write_bytes(state_path, changed_state);
    error.clear();
    check(!store.read(state_path, rom, loaded, error), "a changed SameBoy state is rejected");
    check(error.find("does not match the exact SameBoy state") != std::string::npos,
          "state mismatch names the coherence failure");

    write_bytes(state_path, state);
    auto changed_rom = rom;
    changed_rom[0x123] ^= 1;
    error.clear();
    check(!store.read(state_path, changed_rom, loaded, error), "a changed executed ROM is rejected");
    check(error.find("different executed ROM") != std::string::npos, "ROM mismatch names the identity failure");

    auto sidecar = read_bytes(NativeRendererCheckpointStore::sidecar_path(state_path));
    sidecar.back() ^= 1;
    write_bytes(NativeRendererCheckpointStore::sidecar_path(state_path), sidecar);
    error.clear();
    check(!store.read(state_path, rom, loaded, error), "a one-byte payload mutation is rejected");
    check(error.find("corrupt native renderer payload") != std::string::npos,
          "payload mutation is reported as corruption");
    remove_checkpoint_files(state_path);
}

void test_missing_and_malformed_sidecars() {
    using ffa::app::NativeRendererCheckpointStore;
    const std::filesystem::path state_path = test_path("native_renderer_refusals.state");
    remove_checkpoint_files(state_path);
    const std::vector<std::uint8_t> state{1, 2, 3, 4};
    const std::vector<std::uint8_t> rom(0x4000, 0xA5);
    write_bytes(state_path, state);

    NativeRendererCheckpointStore store;
    ffa::app::NativeRendererPresentationCheckpoint loaded;
    std::string error;
    check(!store.read(state_path, rom, loaded, error), "a legacy state without a sidecar is rejected");
    check(error.find("cannot restore a legacy state") != std::string::npos,
          "missing sidecar explains why native rendering cannot bootstrap from hardware state");

    const std::vector<std::uint8_t> malformed{'b', 'a', 'd', '!'};
    write_bytes(NativeRendererCheckpointStore::sidecar_path(state_path), malformed);
    error.clear();
    check(!store.read(state_path, rom, loaded, error), "a truncated sidecar is rejected");
    check(error.find("not a native renderer checkpoint") != std::string::npos,
          "malformed sidecar is not mistaken for an empty presentation snapshot");
    remove_checkpoint_files(state_path);
}

} // namespace

int main() {
    test_round_trip_and_identity_rejections();
    test_missing_and_malformed_sidecars();
    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
