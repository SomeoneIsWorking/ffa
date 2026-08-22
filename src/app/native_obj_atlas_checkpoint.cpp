#include "app/native_obj_atlas.h"

#include <algorithm>
#include <format>

namespace ffa::app {

bool NativeObjAtlas::capture_checkpoint(NativeObjAtlasCheckpoint& checkpoint, std::string& error) const {
    if (!bound_) {
        error = "native OBJ atlas must be bound before checkpoint capture";
        return false;
    }
    if (!healthy_) {
        error = std::format("cannot checkpoint unhealthy native OBJ atlas: {}", last_error_);
        return false;
    }
    checkpoint.tiles             = tiles_;
    checkpoint.counters          = counters_;
    checkpoint.tile_presentation = presentation_state_.checkpoint();
    checkpoint.pending_drain     = pending_;
    checkpoint.presentation      = presentation_;
    return validate_checkpoint(checkpoint, error);
}

bool NativeObjAtlas::validate_checkpoint(const NativeObjAtlasCheckpoint& checkpoint, std::string& error) const {
    if (!bound_) {
        error = "native OBJ atlas must be bound before checkpoint validation";
        return false;
    }
    if ((checkpoint.tile_presentation.pending_suppressed & ~checkpoint.tile_presentation.pending_tiles).any()) {
        error = "native OBJ checkpoint suppresses a player tile without a pending presentation event";
        return false;
    }
    for (int tile = 16; tile < 256; ++tile) {
        if (checkpoint.tile_presentation.pending_tiles.test(static_cast<std::size_t>(tile)) ||
            checkpoint.tile_presentation.pending_suppressed.test(static_cast<std::size_t>(tile)) ||
            checkpoint.tile_presentation.suppressed.test(static_cast<std::size_t>(tile))) {
            error = std::format("native OBJ checkpoint has impossible player-tile state at ${:02x}", tile);
            return false;
        }
    }
    if (checkpoint.counters.records_consumed !=
        checkpoint.counters.object_tiles_committed + checkpoint.counters.non_object_tiles_ignored) {
        error = "native OBJ checkpoint record counters do not partition the consumed queue";
        return false;
    }
    if (checkpoint.counters.records_consumed > checkpoint.counters.records_snapshotted ||
        checkpoint.counters.player_suppression_events > checkpoint.counters.player_tile_events) {
        error = "native OBJ checkpoint counters violate their event bounds";
        return false;
    }
    if (checkpoint.counters.rom_records + checkpoint.counters.wram_records != checkpoint.counters.records_snapshotted) {
        error = "native OBJ checkpoint source counters do not partition the snapshotted queue";
        return false;
    }
    if (checkpoint.presentation != checkpoint.counters.object_tiles_committed + checkpoint.counters.bootstrap_tiles) {
        error = "native OBJ checkpoint presentation serial disagrees with committed tile history";
        return false;
    }

    const NativeObjPendingDrainCheckpoint& pending = checkpoint.pending_drain;
    if (pending.count > pending.records.size() || pending.mutex > 1) {
        error = std::format("native OBJ checkpoint pending drain count={} mutex={} is invalid", pending.count,
                            pending.mutex);
        return false;
    }
    if (!pending.valid && (pending.count != 0 || pending.mutex != 0)) {
        error = "native OBJ checkpoint has counters attached to an invalid pending drain";
        return false;
    }
    if (pending.valid &&
        checkpoint.counters.records_snapshotted - checkpoint.counters.records_consumed < pending.count) {
        error = "native OBJ checkpoint pending drain exceeds its unconsumed snapshot history";
        return false;
    }
    for (std::size_t index = 0; index < pending.records.size(); ++index) {
        const NativeObjQueueRecordCheckpoint& record = pending.records[index];
        if (index >= pending.count) {
            if (record != NativeObjQueueRecordCheckpoint{}) {
                error = std::format("native OBJ checkpoint has hidden state after pending record {}", pending.count);
                return false;
            }
            continue;
        }
        if (!pending.valid || record.zero != 0 || record.destination < 0x8000 || record.destination >= 0xA000 ||
            (record.destination & 0x0F) != 0) {
            error = std::format("native OBJ checkpoint pending record {} has invalid queue framing", index);
            return false;
        }
        if (record.source == NativeObjSource::kWramQueue) {
            if (record.source_address < 0xC000 ||
                static_cast<std::uint32_t>(record.source_address) + kNativeObjTileBytes > 0xE000) {
                error = std::format("native OBJ checkpoint pending record {} has invalid WRAM source", index);
                return false;
            }
            continue;
        }
        if (record.source != NativeObjSource::kRomQueue) {
            error = std::format("native OBJ checkpoint pending record {} has impossible source", index);
            return false;
        }
        std::array<std::uint8_t, kNativeObjTileBytes> expected{};
        NativeObjSource expected_source = NativeObjSource::kUnknown;
        std::string source_error;
        if (!read_source(record.source_bank, record.source_address, expected, expected_source, source_error) ||
            expected_source != NativeObjSource::kRomQueue || expected != record.source_bytes) {
            error =
                std::format("native OBJ checkpoint pending record {} does not match its executed-ROM source", index);
            return false;
        }
    }

    for (int slot = 0; slot < kNativeObjTiles; ++slot) {
        const NativeObjTile& tile             = checkpoint.tiles[slot];
        const NativeObjProvenance& provenance = tile.provenance;
        if (!tile.valid) {
            const bool raw_is_zero = std::ranges::all_of(tile.raw, [](std::uint8_t value) { return value == 0; });
            if (!raw_is_zero || provenance.source != NativeObjSource::kUnknown || provenance.source_bank != 0 ||
                provenance.source_address != 0 || provenance.presentation != 0 || !provenance.semantic_owner.empty()) {
                error = std::format("native OBJ checkpoint has state attached to invalid tile {}", slot);
                return false;
            }
            continue;
        }
        if (slot >= 256) {
            error = std::format("native OBJ checkpoint claims unobserved VRAM-bank-1 tile {}", slot - 256);
            return false;
        }
        if (provenance.presentation == 0 || provenance.presentation > checkpoint.presentation ||
            provenance.semantic_owner.empty() || provenance.semantic_owner.size() > 128) {
            error = std::format("native OBJ checkpoint tile {} has invalid provenance", slot);
            return false;
        }

        if (provenance.source == NativeObjSource::kWramQueue) {
            if (provenance.source_address < 0xC000 ||
                static_cast<std::uint32_t>(provenance.source_address) + kNativeObjTileBytes > 0xE000) {
                error = std::format("native OBJ checkpoint tile {} has invalid WRAM provenance", slot);
                return false;
            }
            continue;
        }
        switch (provenance.source) {
        case NativeObjSource::kRomQueue:
        case NativeObjSource::kBootDirect:
        case NativeObjSource::kPlayerBootstrap:
        case NativeObjSource::kNpcBootstrap:
        case NativeObjSource::kActiveNpcBootstrap: break;
        case NativeObjSource::kUnknown:
        case NativeObjSource::kWramQueue:
            error = std::format("native OBJ checkpoint tile {} has unknown source provenance", slot);
            return false;
        }
        std::array<std::uint8_t, kNativeObjTileBytes> expected{};
        NativeObjSource expected_source = NativeObjSource::kUnknown;
        std::string source_error;
        if (!read_source(provenance.source_bank, provenance.source_address, expected, expected_source, source_error) ||
            expected_source != NativeObjSource::kRomQueue || expected != tile.raw) {
            error = std::format("native OBJ checkpoint tile {} does not match its executed-ROM provenance", slot);
            return false;
        }
    }
    return true;
}

void NativeObjAtlas::restore_checkpoint(const NativeObjAtlasCheckpoint& checkpoint) {
    tiles_        = checkpoint.tiles;
    counters_     = checkpoint.counters;
    presentation_ = checkpoint.presentation;
    presentation_state_.restore_checkpoint(checkpoint.tile_presentation);
    pending_ = checkpoint.pending_drain;
    decoded_.fill(0);
    for (int bank = 0; bank < 2; ++bank) {
        for (int tile_number = 0; tile_number < 256; ++tile_number)
            decode_tile(static_cast<std::uint8_t>(bank), static_cast<std::uint8_t>(tile_number));
    }
    healthy_ = true;
    last_error_.clear();
    ++revision_;
}

} // namespace ffa::app
