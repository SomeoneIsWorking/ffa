// CPU-owned OBJ tile pixels reconstructed from FFA's semantic graphics-copy stream.
#pragma once

#include <array>
#include <bitset>
#include <cstddef>
#include <cstdint>
#include <span>
#include <string>
#include <string_view>

namespace ffa::gb {
class Machine;
class SymbolTable;
} // namespace ffa::gb

namespace ffa::app {

inline constexpr int kNativeObjTileBytes   = 16;
inline constexpr int kNativeObjTiles       = 512; // 256 tiles in each CGB VRAM bank
inline constexpr int kNativeObjAtlasWidth  = 128;
inline constexpr int kNativeObjAtlasHeight = 256;

enum class NativeObjSource : std::uint8_t {
    kUnknown,
    kRomQueue,
    kWramQueue,
    kBootDirect,
    kPlayerBootstrap,
    kNpcBootstrap,
    kActiveNpcBootstrap,
};

struct NativeObjProvenance {
    NativeObjSource source       = NativeObjSource::kUnknown;
    std::uint8_t source_bank     = 0;
    std::uint16_t source_address = 0;
    std::uint64_t presentation   = 0;
    std::string semantic_owner;
};

struct NativeObjTile {
    std::array<std::uint8_t, kNativeObjTileBytes> raw{};
    NativeObjProvenance provenance;
    bool valid = false;
};

struct NativeObjAtlasCounters {
    std::uint64_t vblank_entries            = 0;
    std::uint64_t continuations             = 0;
    std::uint64_t records_snapshotted       = 0;
    std::uint64_t records_consumed          = 0;
    std::uint64_t rom_records               = 0;
    std::uint64_t wram_records              = 0;
    std::uint64_t object_tiles_committed    = 0;
    std::uint64_t non_object_tiles_ignored  = 0;
    std::uint64_t bootstrap_tiles           = 0;
    std::uint64_t empty_drains              = 0;
    std::uint64_t busy_drains               = 0;
    std::uint64_t invariant_errors          = 0;
    std::uint64_t player_tile_events        = 0;
    std::uint64_t player_suppression_events = 0;
    std::uint64_t suppression_presentations = 0;
};

struct NativeObjBootstrapResult {
    int boot_tiles              = 0;
    int player_tiles            = 0;
    int npc_tiles               = 0;
    int npc_types               = 0;
    int active_owner_tiles      = 0;
    int active_owners           = 0;
    int pending_tiles_unknown   = 0;
    int player_suppressed_tiles = 0;
};

enum class NativeObjBootstrapScope : std::uint8_t {
    kBootOnly,
    kPresentedOwners,
};

struct NativeObjTilePresentationCheckpoint {
    std::bitset<256> pending_suppressed;
    std::bitset<256> pending_tiles;
    std::bitset<256> suppressed;
};

// Exact entry-boundary snapshot of one six-byte graphics-copy request. Source bytes are retained
// because a WRAM producer may overwrite them before a save state resumes at the matching VBlank
// return boundary.
struct NativeObjQueueRecordCheckpoint {
    std::uint8_t zero            = 0;
    std::uint8_t source_bank     = 0;
    std::uint16_t destination    = 0;
    std::uint16_t source_address = 0;
    std::array<std::uint8_t, kNativeObjTileBytes> source_bytes{};
    NativeObjSource source = NativeObjSource::kUnknown;

    bool same_request(const NativeObjQueueRecordCheckpoint& other) const;
    bool operator==(const NativeObjQueueRecordCheckpoint&) const = default;
};

struct NativeObjPendingDrainCheckpoint {
    std::array<NativeObjQueueRecordCheckpoint, 128> records{};
    std::uint8_t count = 0;
    std::uint8_t mutex = 0;
    bool valid         = false;

    bool operator==(const NativeObjPendingDrainCheckpoint&) const = default;
};

// playerSpritesLoadTile owns one semantic fact that the graphics-copy queue cannot express in DX:
// an $ff source-table entry means that the destination tile must not present historical pixels.
// Calls happen during game logic; their visibility becomes current only at the shared VBlank commit.
class NativeObjTilePresentation {
  public:
    bool observe_player_tile(std::uint8_t source_index, std::uint8_t destination_offset);
    bool present();
    void seed(std::uint8_t tile_number, bool suppressed);
    void reset();

    NativeObjTilePresentationCheckpoint checkpoint() const;
    void restore_checkpoint(const NativeObjTilePresentationCheckpoint& checkpoint);

    bool suppressed(std::uint8_t tile_number) const { return suppressed_.test(tile_number); }

  private:
    std::bitset<256> pending_suppressed_;
    std::bitset<256> pending_tiles_;
    std::bitset<256> suppressed_;
};

struct NativeObjAtlasCheckpoint {
    std::array<NativeObjTile, kNativeObjTiles> tiles;
    NativeObjAtlasCounters counters;
    NativeObjTilePresentationCheckpoint tile_presentation;
    NativeObjPendingDrainCheckpoint pending_drain;
    std::uint64_t presentation = 0;
};

struct NativeObjAtlasOracle {
    int valid_tiles      = 0;
    int unknown_tiles    = 256;
    int compared_bytes   = 0;
    int missing_bytes    = 0;
    int differed_tiles   = 0;
    int differed_bytes   = 0;
    bool tracker_healthy = false;

    bool passed() const {
        return tracker_healthy && valid_tiles > 0 && compared_bytes == valid_tiles * kNativeObjTileBytes &&
               missing_bytes == 0 && differed_tiles == 0 && differed_bytes == 0;
    }
};

// This is a presentation observer, not an emulator override. It watches the queue at the start of
// vblankGraphicsVRAMCopy and validates the compacted suffix at the instruction immediately after
// that routine returns. Only the proven-consumed prefix reaches the native atlas. Neither the
// shipping update nor bootstrap path reads VRAM, OAM, or palette RAM.
class NativeObjAtlas {
  public:
    NativeObjAtlas()                                 = default;
    NativeObjAtlas(const NativeObjAtlas&)            = delete;
    NativeObjAtlas& operator=(const NativeObjAtlas&) = delete;
    NativeObjAtlas(NativeObjAtlas&&)                 = delete;
    NativeObjAtlas& operator=(NativeObjAtlas&&)      = delete;

    bool bind(gb::Machine& machine, const gb::SymbolTable& symbols, std::span<const std::uint8_t> executed_rom,
              std::string& error);

    // Reconstructs only state with a proved semantic source: the 28 direct boot copies, the current
    // player animation, active NPC runtime owners, and the three room NPC preload types. It clears
    // old native history first, which is required after loading a guest save state. Pending guest
    // requests remain pending and are observed at real VBlank presentation; they are not pre-applied.
    bool reset_and_seed_required(NativeObjBootstrapScope scope, NativeObjBootstrapResult& result, std::string& error);

    // Component checkpoint seam. Disk identity, hashing, and guest/native load ordering belong to
    // the renderer checkpoint coordinator. This owner validates only its atlas invariants.
    bool capture_checkpoint(NativeObjAtlasCheckpoint& checkpoint, std::string& error) const;
    bool validate_checkpoint(const NativeObjAtlasCheckpoint& checkpoint, std::string& error) const;
    void restore_checkpoint(const NativeObjAtlasCheckpoint& checkpoint);

    // Diagnostic oracle only. Shipping never supplies VRAM to this class. Because the input is an
    // ordinary span, a test can mutate one copied byte and prove the oracle reports the other
    // answer without adding a second implementation of the atlas rules.
    NativeObjAtlasOracle compare_with_vram(std::span<const std::uint8_t> vram) const;

    const NativeObjTile& tile(int vram_bank, std::uint8_t tile_number) const;
    bool renderable(int vram_bank, std::uint8_t tile_number) const;
    bool suppressed(std::uint8_t tile_number) const { return presentation_state_.suppressed(tile_number); }
    std::span<const std::uint8_t> decoded_pixels() const { return decoded_; }
    std::uint64_t revision() const { return revision_; }
    bool healthy() const { return healthy_; }
    const std::string& last_error() const { return last_error_; }
    const NativeObjAtlasCounters& counters() const { return counters_; }

  private:
    using QueueRecord  = NativeObjQueueRecordCheckpoint;
    using PendingDrain = NativeObjPendingDrainCheckpoint;

    struct SeedCopy {
        std::uint8_t source_bank      = 0;
        std::uint16_t source_address  = 0;
        std::uint8_t destination_tile = 0;
        NativeObjSource source        = NativeObjSource::kUnknown;
        std::string semantic_owner;
    };

    static constexpr int kMaxBootstrapCopies = 320;
    using SeedList                           = std::array<SeedCopy, kMaxBootstrapCopies>;

    void observe_vblank_entry();
    void observe_vblank_return();
    void observe_player_tile();
    bool read_queue_record(int index, QueueRecord& record, bool capture_source, std::string& error) const;
    bool read_source(std::uint8_t bank, std::uint16_t address, std::array<std::uint8_t, kNativeObjTileBytes>& bytes,
                     NativeObjSource& source, std::string& error) const;
    bool rom_byte(std::uint8_t bank, std::uint16_t address, std::uint8_t& value) const;
    bool append_required_seeds(NativeObjBootstrapScope scope, SeedList& seeds, int& count, std::bitset<256>& suppressed,
                               NativeObjBootstrapResult& result, std::string& error) const;
    bool append_npc_type_seeds(std::uint8_t type, NativeObjSource provenance, std::string_view owner, SeedList& seeds,
                               int& count, int& tiles, std::string& error) const;
    bool append_seed(SeedList& seeds, int& count, const SeedCopy& seed, std::string& error) const;
    void commit_tile(std::uint8_t vram_bank, std::uint8_t tile_number,
                     std::span<const std::uint8_t, kNativeObjTileBytes> raw, NativeObjProvenance provenance);
    void decode_tile(std::uint8_t vram_bank, std::uint8_t tile_number);
    void clear_atlas();
    void latch_error(std::string message);

    gb::Machine* machine_ = nullptr;
    std::span<const std::uint8_t> rom_;
    std::uint16_t queue_data_address_          = 0;
    std::uint16_t queue_count_address_         = 0;
    std::uint16_t queue_mutex_address_         = 0;
    std::uint16_t player_animation_address_    = 0;
    std::uint16_t npc_spawn_types_address_     = 0;
    std::uint16_t npc_runtime_data_address_    = 0;
    std::uint16_t initial_load_address_        = 0;
    std::uint16_t player_tile_numbers_address_ = 0;
    std::uint16_t player_graphics_address_     = 0;
    std::uint16_t npc_data_table_address_      = 0;
    std::uint16_t player_tile_loader_address_  = 0;
    std::array<NativeObjTile, kNativeObjTiles> tiles_{};
    std::array<std::uint8_t, kNativeObjAtlasWidth * kNativeObjAtlasHeight> decoded_{};
    PendingDrain pending_;
    NativeObjAtlasCounters counters_;
    NativeObjTilePresentation presentation_state_;
    std::uint64_t revision_     = 0;
    std::uint64_t presentation_ = 0;
    bool bound_                 = false;
    bool dx_player_semantics_   = false;
    bool healthy_               = true;
    std::string last_error_;
};

} // namespace ffa::app
