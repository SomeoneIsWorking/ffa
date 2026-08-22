#include "app/native_obj_atlas.h"

#include <algorithm>
#include <format>
#include <utility>

#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::app {
namespace {

constexpr std::size_t kRomBankSize        = 0x4000;
constexpr int kQueueCapacity              = 128; // wTileCopyRequestData is 768 bytes, six bytes per request
constexpr int kQueueRecordBytes           = 6;
constexpr std::uint16_t kVblankCopyReturn = 0x0074;
constexpr std::uint16_t kObjectTileEnd    = 0x9000;
constexpr std::uint16_t kVramEnd          = 0xA000;
constexpr int kInitialLoadRecords         = 28;
constexpr int kNpcRecordBytes             = 24;
constexpr int kNpcRecordCount             = 191;
constexpr int kRoomNpcTypes               = 3;
constexpr int kNpcRuntimeRecords          = 8;
constexpr std::size_t kDxImageSize        = 1024 * 1024;

std::uint16_t little_endian(std::uint8_t low, std::uint8_t high) {
    return static_cast<std::uint16_t>(low | static_cast<std::uint16_t>(high) << 8);
}

std::uint8_t swapped(std::uint8_t value) { return static_cast<std::uint8_t>((value << 4) | (value >> 4)); }

const gb::Symbol* require_symbol(const gb::SymbolTable& symbols, std::string_view name, std::string& error) {
    const gb::Symbol* symbol = symbols.find(name);
    if (!symbol) error = std::format("native OBJ atlas needs {} in rom.sym", name);
    return symbol;
}

} // namespace

bool NativeObjTilePresentation::observe_player_tile(std::uint8_t source_index, std::uint8_t destination_offset) {
    if ((destination_offset & 0x0F) != 0) return false;
    const std::size_t tile = destination_offset / kNativeObjTileBytes;
    pending_suppressed_.set(tile, source_index == 0xFF);
    pending_tiles_.set(tile);
    return true;
}

bool NativeObjTilePresentation::present() {
    bool changed = false;
    for (std::size_t tile = 0; tile < pending_tiles_.size(); ++tile) {
        if (!pending_tiles_.test(tile)) continue;
        const bool next = pending_suppressed_.test(tile);
        changed |= suppressed_.test(tile) != next;
        suppressed_.set(tile, next);
    }
    pending_tiles_.reset();
    pending_suppressed_.reset();
    return changed;
}

void NativeObjTilePresentation::seed(std::uint8_t tile_number, bool suppressed) {
    suppressed_.set(tile_number, suppressed);
}

void NativeObjTilePresentation::reset() {
    pending_suppressed_.reset();
    pending_tiles_.reset();
    suppressed_.reset();
}

NativeObjTilePresentationCheckpoint NativeObjTilePresentation::checkpoint() const {
    return {pending_suppressed_, pending_tiles_, suppressed_};
}

void NativeObjTilePresentation::restore_checkpoint(const NativeObjTilePresentationCheckpoint& checkpoint) {
    pending_suppressed_ = checkpoint.pending_suppressed;
    pending_tiles_      = checkpoint.pending_tiles;
    suppressed_         = checkpoint.suppressed;
}

bool NativeObjQueueRecordCheckpoint::same_request(const NativeObjQueueRecordCheckpoint& other) const {
    return zero == other.zero && source_bank == other.source_bank && destination == other.destination &&
           source_address == other.source_address;
}

bool NativeObjAtlas::bind(gb::Machine& machine, const gb::SymbolTable& symbols,
                          std::span<const std::uint8_t> executed_rom, std::string& error) {
    if (bound_) {
        error = "native OBJ atlas is already bound";
        return false;
    }
    if (executed_rom.size() < kRomBankSize) {
        error = std::format("native OBJ atlas received only {} ROM bytes", executed_rom.size());
        return false;
    }

    const gb::Symbol* vblank_copy = require_symbol(symbols, "vblankGraphicsVRAMCopy", error);
    if (!vblank_copy) return false;
    const gb::Symbol* random = require_symbol(symbols, "getRandomByte", error);
    if (!random) return false;
    const gb::Symbol* queue_data = require_symbol(symbols, "wTileCopyRequestData", error);
    if (!queue_data) return false;
    const gb::Symbol* queue_count = require_symbol(symbols, "wTileCopyRequestCount", error);
    if (!queue_count) return false;
    const gb::Symbol* queue_mutex = require_symbol(symbols, "wTileCopyRequestMutex", error);
    if (!queue_mutex) return false;
    const gb::Symbol* player_animation = require_symbol(symbols, "wPlayerAnimation", error);
    if (!player_animation) return false;
    const gb::Symbol* npc_spawn_types = require_symbol(symbols, "wNPCSpawnTypes", error);
    if (!npc_spawn_types) return false;
    const gb::Symbol* npc_runtime_data = require_symbol(symbols, "wNpcRuntimeData", error);
    if (!npc_runtime_data) return false;
    const gb::Symbol* initial_load = require_symbol(symbols, "initialVRAMLoad", error);
    if (!initial_load) return false;
    const gb::Symbol* player_tile_numbers = require_symbol(symbols, "playerTileNumbers", error);
    if (!player_tile_numbers) return false;
    const gb::Symbol* player_graphics = require_symbol(symbols, "gfxPlayer", error);
    if (!player_graphics) return false;
    const gb::Symbol* npc_data_table = require_symbol(symbols, "npcDataTable", error);
    if (!npc_data_table) return false;
    const gb::Symbol* player_tile_loader = require_symbol(symbols, "playerSpritesLoadTile", error);
    if (!player_tile_loader) return false;

    // $0074 is not an arbitrary delay: it is the instruction immediately after the sole CALL to
    // vblankGraphicsVRAMCopy in the VBlank handler. Validate both adjacent calls against the exact
    // executed image before treating it as a semantic return boundary. This holds for base and DX.
    const auto is_call_to = [&](std::uint16_t at, std::uint16_t target) {
        return static_cast<std::size_t>(at) + 2 < executed_rom.size() && executed_rom[at] == 0xCD &&
               little_endian(executed_rom[at + 1], executed_rom[at + 2]) == target;
    };
    if (!is_call_to(0x0071, vblank_copy->addr) || !is_call_to(kVblankCopyReturn, random->addr)) {
        error = std::format("executed ROM does not contain VBlank copy ${:04x} followed by RNG ${:04x} at $0071/$0074",
                            vblank_copy->addr, random->addr);
        return false;
    }
    if (!queue_data->is_wram() || !queue_count->is_wram() || !queue_mutex->is_wram() ||
        queue_count->addr != queue_data->addr + kQueueCapacity * kQueueRecordBytes ||
        queue_mutex->addr != queue_count->addr + 1) {
        error = "tile-copy queue symbols do not describe the proved 128 x 6-byte WRAM layout";
        return false;
    }
    if (player_tile_loader->bank != 0 ||
        static_cast<std::size_t>(player_tile_loader->addr) + 3 >= executed_rom.size() ||
        executed_rom[player_tile_loader->addr] != 0x2A || executed_rom[player_tile_loader->addr + 1] != 0xFE ||
        executed_rom[player_tile_loader->addr + 2] != 0xFF || executed_rom[player_tile_loader->addr + 3] != 0x28) {
        error = "executed ROM does not preserve playerSpritesLoadTile's [HL] / $ff semantic boundary";
        return false;
    }

    machine_                     = &machine;
    rom_                         = executed_rom;
    queue_data_address_          = queue_data->addr;
    queue_count_address_         = queue_count->addr;
    queue_mutex_address_         = queue_mutex->addr;
    player_animation_address_    = player_animation->addr;
    npc_spawn_types_address_     = npc_spawn_types->addr;
    npc_runtime_data_address_    = npc_runtime_data->addr;
    initial_load_address_        = initial_load->addr;
    player_tile_numbers_address_ = player_tile_numbers->addr;
    player_graphics_address_     = player_graphics->addr;
    npc_data_table_address_      = npc_data_table->addr;
    player_tile_loader_address_  = player_tile_loader->addr;
    dx_player_semantics_         = executed_rom.size() == kDxImageSize;
    machine.watch_execute(vblank_copy->addr, [this] { observe_vblank_entry(); });
    machine.watch_execute(kVblankCopyReturn, [this] { observe_vblank_return(); });
    machine.watch_execute(player_tile_loader_address_, [this] { observe_player_tile(); });
    bound_ = true;
    lucent::info("render", "native OBJ boundary: queue ${:04x} at VBlank ${:04x}, return ${:04x}", queue_data_address_,
                 vblank_copy->addr, kVblankCopyReturn);
    return true;
}

bool NativeObjAtlas::rom_byte(std::uint8_t bank, std::uint16_t address, std::uint8_t& value) const {
    std::size_t offset = 0;
    if (address < 0x4000) {
        offset = address;
    } else if (address < 0x8000) {
        int effective_bank                = bank;
        const std::uint8_t cartridge_type = rom_.size() > 0x147 ? rom_[0x147] : 0;
        if (cartridge_type == 0x05 || cartridge_type == 0x06) {
            effective_bank &= 0x0F;
            if (effective_bank == 0) effective_bank = 1;
        }
        offset = static_cast<std::size_t>(effective_bank) * kRomBankSize + (address - 0x4000);
    } else {
        return false;
    }
    if (offset >= rom_.size()) return false;
    value = rom_[offset];
    return true;
}

bool NativeObjAtlas::read_source(std::uint8_t bank, std::uint16_t address,
                                 std::array<std::uint8_t, kNativeObjTileBytes>& bytes, NativeObjSource& source,
                                 std::string& error) const {
    const std::uint32_t end = static_cast<std::uint32_t>(address) + kNativeObjTileBytes;
    if ((address < 0x4000 && end <= 0x4000) || (address >= 0x4000 && address < 0x8000 && end <= 0x8000)) {
        for (int i = 0; i < kNativeObjTileBytes; ++i) {
            if (!rom_byte(bank, static_cast<std::uint16_t>(address + i), bytes[i])) {
                error = std::format("tile source {:02x}:{:04x} exceeds the executed ROM", bank, address);
                return false;
            }
        }
        source = NativeObjSource::kRomQueue;
        return true;
    }
    if (address >= 0xC000 && end <= 0xE000) {
        for (int i = 0; i < kNativeObjTileBytes; ++i)
            bytes[i] = machine_->peek(static_cast<std::uint16_t>(address + i));
        source = NativeObjSource::kWramQueue;
        return true;
    }
    error = std::format("tile source {:02x}:{:04x} is outside proved ROM/WRAM CPU-bus regions", bank, address);
    return false;
}

bool NativeObjAtlas::read_queue_record(int index, QueueRecord& record, bool capture_source, std::string& error) const {
    if (index < 0 || index >= kQueueCapacity) {
        error = std::format("tile-copy queue index {} is outside 0..127", index);
        return false;
    }
    const std::uint16_t at = static_cast<std::uint16_t>(queue_data_address_ + index * kQueueRecordBytes);
    record.zero            = machine_->peek(at);
    record.source_bank     = machine_->peek(static_cast<std::uint16_t>(at + 1));
    record.destination     = little_endian(machine_->peek(static_cast<std::uint16_t>(at + 2)),
                                           machine_->peek(static_cast<std::uint16_t>(at + 3)));
    record.source_address  = little_endian(machine_->peek(static_cast<std::uint16_t>(at + 4)),
                                           machine_->peek(static_cast<std::uint16_t>(at + 5)));
    // DX's bank10:$7080 writes these same first two bytes as `ld [HL],$00 / ld [HL+],A`,
    // where A is the effective bank after its bank-$19 predicate. The patched consumer still
    // POPs AF and writes A to $2100, independently proving byte 1 is the source bank.
    if (record.zero != 0) {
        error = std::format("tile-copy request {} has nonzero AF padding ${:02x}", index, record.zero);
        return false;
    }
    if (record.destination < 0x8000 || record.destination >= kVramEnd || (record.destination & 0x0F) != 0) {
        error = std::format("tile-copy request {} has invalid destination ${:04x}", index, record.destination);
        return false;
    }
    if (!capture_source) return true;
    return read_source(record.source_bank, record.source_address, record.source_bytes, record.source, error);
}

void NativeObjAtlas::observe_player_tile() {
    if (!dx_player_semantics_ || !healthy_) return;
    const gb::Machine::Registers registers = machine_->registers();
    const std::uint8_t source_index        = machine_->peek(registers.hl);
    if (registers.b() != kNativeObjTileBytes || !presentation_state_.observe_player_tile(source_index, registers.c())) {
        latch_error(std::format("playerSpritesLoadTile has invalid B=${:02x} C=${:02x}", registers.b(), registers.c()));
        return;
    }
    ++counters_.player_tile_events;
    if (source_index == 0xFF) ++counters_.player_suppression_events;
}

void NativeObjAtlas::observe_vblank_entry() {
    ++counters_.vblank_entries;
    if (!healthy_) return;
    if (pending_.valid) {
        latch_error("nested VBlank tile-copy snapshot before the prior return boundary");
        pending_ = {};
        return;
    }

    PendingDrain snapshot;
    snapshot.count = machine_->peek(queue_count_address_);
    snapshot.mutex = machine_->peek(queue_mutex_address_);
    if (snapshot.count > kQueueCapacity) {
        latch_error(std::format("tile-copy queue count {} exceeds capacity {}", snapshot.count, kQueueCapacity));
        return;
    }
    if (snapshot.mutex > 1) {
        latch_error(std::format("tile-copy mutex is {}, expected binary state 0 or 1", snapshot.mutex));
        return;
    }
    for (int i = 0; i < snapshot.count; ++i) {
        std::string error;
        if (!read_queue_record(i, snapshot.records[i], true, error)) {
            latch_error(std::move(error));
            return;
        }
        if (snapshot.records[i].source == NativeObjSource::kRomQueue) ++counters_.rom_records;
        else ++counters_.wram_records;
    }
    counters_.records_snapshotted += snapshot.count;
    snapshot.valid = true;
    pending_       = snapshot;
}

void NativeObjAtlas::observe_vblank_return() {
    ++counters_.continuations;
    if (!healthy_ || !pending_.valid) return;
    const PendingDrain before    = std::exchange(pending_, {});
    const std::uint8_t remaining = machine_->peek(queue_count_address_);
    const std::uint8_t mutex     = machine_->peek(queue_mutex_address_);
    if (remaining > kQueueCapacity || mutex > 1) {
        latch_error(std::format("post-VBlank queue state count={} mutex={} is invalid", remaining, mutex));
        return;
    }

    if (before.count == 0) ++counters_.empty_drains;
    if (before.mutex != 0) ++counters_.busy_drains;
    if ((before.count == 0 || before.mutex != 0) && remaining != before.count) {
        latch_error(std::format("VBlank changed a queue it had to leave untouched: {} -> {}", before.count, remaining));
        return;
    }
    if (remaining > before.count) {
        latch_error(
            std::format("VBlank tile-copy queue grew from {} to {} inside its consumer", before.count, remaining));
        return;
    }
    if (before.mutex == 0 && before.count > 0 && mutex != 0) {
        latch_error(std::format("VBlank tile-copy consumer returned with mutex {}", mutex));
        return;
    }

    const int consumed = before.count - remaining;
    for (int i = 0; i < remaining; ++i) {
        QueueRecord after;
        std::string error;
        if (!read_queue_record(i, after, false, error)) {
            latch_error(std::move(error));
            return;
        }
        if (!after.same_request(before.records[consumed + i])) {
            latch_error(std::format("post-VBlank request {} is not original suffix record {}", i, consumed + i));
            return;
        }
    }

    bool atlas_changed = false;
    for (int i = 0; i < consumed; ++i) {
        const QueueRecord& record = before.records[i];
        ++counters_.records_consumed;
        if (record.destination >= kObjectTileEnd) {
            ++counters_.non_object_tiles_ignored;
            continue;
        }
        const std::uint8_t tile_number = static_cast<std::uint8_t>((record.destination - 0x8000) / 16);
        commit_tile(0, tile_number, record.source_bytes,
                    {record.source, record.source_bank, record.source_address, ++presentation_, "VBlank queue"});
        ++counters_.object_tiles_committed;
        atlas_changed = true;
    }
    if (dx_player_semantics_ && presentation_state_.present()) {
        // C is the byte offset from $8000, so the semantic loader can address OBJ slots $00-$0f.
        // Redecode that bounded destination set from native raw provenance; suppressed slots decode
        // to transparent colour index zero without altering the historical bytes used by the oracle.
        for (int tile = 0; tile < 16; ++tile) decode_tile(0, static_cast<std::uint8_t>(tile));
        ++counters_.suppression_presentations;
        atlas_changed = true;
    }
    if (atlas_changed) ++revision_;
}

bool NativeObjAtlas::append_seed(SeedList& seeds, int& count, const SeedCopy& seed, std::string& error) const {
    if (count >= static_cast<int>(seeds.size())) {
        error = "semantic OBJ bootstrap exceeded its 96-copy proved bound";
        return false;
    }
    std::array<std::uint8_t, kNativeObjTileBytes> ignored{};
    NativeObjSource source = NativeObjSource::kUnknown;
    if (!read_source(seed.source_bank, seed.source_address, ignored, source, error)) return false;
    if (source != NativeObjSource::kRomQueue) {
        error = std::format("semantic OBJ bootstrap {} is not ROM-backed", seed.semantic_owner);
        return false;
    }
    seeds[count++] = seed;
    return true;
}

bool NativeObjAtlas::append_npc_type_seeds(std::uint8_t type, NativeObjSource provenance, std::string_view owner,
                                           SeedList& seeds, int& count, int& tiles, std::string& error) const {
    if (type >= kNpcRecordCount) {
        error = std::format("{} has invalid NPC type ${:02x}", owner, type);
        return false;
    }
    const std::uint16_t record = static_cast<std::uint16_t>(npc_data_table_address_ + type * kNpcRecordBytes);
    std::array<std::uint8_t, 8> fields{};
    for (int i = 0; i < static_cast<int>(fields.size()); ++i) {
        if (!rom_byte(3, static_cast<std::uint16_t>(record + i), fields[i])) {
            error = std::format("NPC type ${:02x} record exceeds bank03", type);
            return false;
        }
    }
    const std::uint8_t packed_destination = swapped(fields[2]);
    const std::uint16_t destination =
        static_cast<std::uint16_t>(((packed_destination & 0x0F) | 0x80) << 8 | (packed_destination & 0xF0));
    const int copies                = fields[3] * 2;
    const std::uint16_t source_base = little_endian(fields[4], fields[5]);
    const std::uint16_t order       = little_endian(fields[6], fields[7]);
    const std::uint8_t source_bank  = static_cast<std::uint8_t>(8 + ((swapped(fields[5]) >> 2) & 3));
    if (copies <= 0 || destination + copies * 16 > kObjectTileEnd) {
        error = std::format("NPC type ${:02x} has invalid {}-tile destination ${:04x}", type, copies, destination);
        return false;
    }
    for (int i = 0; i < copies; ++i) {
        std::uint8_t index = 0;
        if (!rom_byte(3, static_cast<std::uint16_t>(order + i), index)) {
            error = std::format("NPC type ${:02x} tile-order list exceeds bank03", type);
            return false;
        }
        const std::uint16_t raw_source     = static_cast<std::uint16_t>(source_base + index * 16);
        const std::uint16_t source_address = static_cast<std::uint16_t>((raw_source & 0x3FFF) | 0x4000);
        if (!append_seed(seeds, count,
                         {source_bank, source_address, static_cast<std::uint8_t>((destination - 0x8000) / 16 + i),
                          provenance, std::format("{} type ${:02x}", owner, type)},
                         error))
            return false;
        ++tiles;
    }
    return true;
}

bool NativeObjAtlas::append_required_seeds(NativeObjBootstrapScope scope, SeedList& seeds, int& count,
                                           std::bitset<256>& suppressed, NativeObjBootstrapResult& result,
                                           std::string& error) const {
    // LCD-off startup copies: 28 records [destination, bank-8 source]. They are outside the runtime
    // request queue, so a native atlas that starts from a save state must replay their semantics.
    for (int i = 0; i < kInitialLoadRecords; ++i) {
        std::uint8_t dst_lo = 0, dst_hi = 0, src_lo = 0, src_hi = 0;
        const std::uint16_t record = static_cast<std::uint16_t>(initial_load_address_ + i * 4);
        if (!rom_byte(0, record, dst_lo) || !rom_byte(0, static_cast<std::uint16_t>(record + 1), dst_hi) ||
            !rom_byte(0, static_cast<std::uint16_t>(record + 2), src_lo) ||
            !rom_byte(0, static_cast<std::uint16_t>(record + 3), src_hi)) {
            error = "initialVRAMLoad extends beyond ROM0";
            return false;
        }
        const std::uint16_t destination = little_endian(dst_lo, dst_hi);
        if (destination < 0x8000 || destination >= kObjectTileEnd || (destination & 0x0F) != 0) {
            error = std::format("initialVRAMLoad record {} has non-OBJ destination ${:04x}", i, destination);
            return false;
        }
        if (!append_seed(seeds, count,
                         {8, little_endian(src_lo, src_hi), static_cast<std::uint8_t>((destination - 0x8000) / 16),
                          NativeObjSource::kBootDirect, "initialVRAMLoad"},
                         error))
            return false;
        ++result.boot_tiles;
    }

    if (scope == NativeObjBootstrapScope::kBootOnly) return true;

    // Current player animation: bank01's four-byte order entry selects four bank08 gfxPlayer tiles
    // for OBJ slots 0..3. In DX, $ff is not a ROM source: playerSpritesLoadTile records that exact
    // destination as semantically suppressed while leaving its historical raw pixels untouched.
    const std::uint8_t animation = machine_->peek(player_animation_address_);
    if (animation == 0xFF) {
        error = "player animation is $ff, so its presented pre-request tile order is not recoverable";
        return false;
    }
    const std::uint16_t player_offset = static_cast<std::uint16_t>((animation & 3) << 8 | (animation & 0xFC));
    for (int i = 0; i < 4; ++i) {
        std::uint8_t tile_index = 0;
        if (!rom_byte(1, static_cast<std::uint16_t>(player_tile_numbers_address_ + player_offset + i), tile_index)) {
            error = std::format("player animation ${:02x} has no tile-order entry", animation);
            return false;
        }
        if (tile_index == 0xFF) {
            if (!dx_player_semantics_) {
                if (!append_seed(seeds, count,
                                 {8, 0x5A00, static_cast<std::uint8_t>(i), NativeObjSource::kPlayerBootstrap,
                                  std::format("base blank player animation ${:02x}", animation)},
                                 error))
                    return false;
                ++result.player_tiles;
                continue;
            }
            suppressed.set(static_cast<std::size_t>(i));
            ++result.player_suppressed_tiles;
            continue;
        }
        if (!append_seed(seeds, count,
                         {8, static_cast<std::uint16_t>(player_graphics_address_ + tile_index * 16),
                          static_cast<std::uint8_t>(i), NativeObjSource::kPlayerBootstrap,
                          std::format("player animation ${:02x}", animation)},
                         error))
            return false;
        ++result.player_tiles;
    }

    // A persistent follower can outlive the room preload that chose wNPCSpawnTypes. Each active
    // runtime owner retains its exact npcDataTable pointer at bytes $12-$13. Replay active owners
    // before current-room preloads: boot < persistent owner < current room is the guest's ordering,
    // so any deliberate destination overlap still resolves to the current room's graphics.
    std::array<bool, kNpcRecordCount> active_types{};
    for (int runtime = 0; runtime < kNpcRuntimeRecords; ++runtime) {
        const std::uint16_t at = static_cast<std::uint16_t>(npc_runtime_data_address_ + runtime * kNpcRecordBytes);
        if (machine_->peek(at) == 0xFF) continue;
        const std::uint16_t record = little_endian(machine_->peek(static_cast<std::uint16_t>(at + 0x12)),
                                                   machine_->peek(static_cast<std::uint16_t>(at + 0x13)));
        if (record < npc_data_table_address_ || (record - npc_data_table_address_) % kNpcRecordBytes != 0) {
            error = std::format("active NPC runtime {} has invalid data-table pointer ${:04x}", runtime, record);
            return false;
        }
        const int type = (record - npc_data_table_address_) / kNpcRecordBytes;
        if (type >= kNpcRecordCount) {
            error = std::format("active NPC runtime {} points past npcDataTable: ${:04x}", runtime, record);
            return false;
        }
        if (active_types[type]) continue;
        active_types[type] = true;
        if (!append_npc_type_seeds(static_cast<std::uint8_t>(type), NativeObjSource::kActiveNpcBootstrap,
                                   std::format("active NPC runtime {}", runtime), seeds, count,
                                   result.active_owner_tiles, error))
            return false;
        ++result.active_owners;
    }

    // The current room then preloads exactly three randomized NPC types. Keep this pass after
    // persistent owners because npcLoadTiles used the same order on the running guest.
    for (int preload = 0; preload < kRoomNpcTypes; ++preload) {
        const std::uint8_t type = machine_->peek(static_cast<std::uint16_t>(npc_spawn_types_address_ + preload));
        if (!append_npc_type_seeds(type, NativeObjSource::kNpcBootstrap, std::format("NPC preload {}", preload), seeds,
                                   count, result.npc_tiles, error))
            return false;
        ++result.npc_types;
    }
    return true;
}

bool NativeObjAtlas::reset_and_seed_required(NativeObjBootstrapScope scope, NativeObjBootstrapResult& result,
                                             std::string& error) {
    if (!bound_) {
        error = "native OBJ atlas must be bound before bootstrap";
        return false;
    }
    clear_atlas();
    healthy_ = true;
    last_error_.clear();
    result = {};
    SeedList seeds{};
    int seed_count = 0;
    std::bitset<256> suppressed;
    if (!append_required_seeds(scope, seeds, seed_count, suppressed, result, error)) {
        latch_error(error);
        return false;
    }

    // A queued request has not reached presentation yet. Semantic state may already name the NEW
    // animation, while the displayed destination still contains historical pixels. Those slots
    // must stay unknown until the real VBlank consumer commits the request.
    std::array<bool, 256> pending_destinations{};
    if (scope == NativeObjBootstrapScope::kPresentedOwners) {
        const std::uint8_t pending_count = machine_->peek(queue_count_address_);
        const std::uint8_t pending_mutex = machine_->peek(queue_mutex_address_);
        if (pending_count > kQueueCapacity || pending_mutex > 1) {
            error =
                std::format("cannot bootstrap invalid pending queue count={} mutex={}", pending_count, pending_mutex);
            latch_error(error);
            return false;
        }
        for (int i = 0; i < pending_count; ++i) {
            QueueRecord record;
            if (!read_queue_record(i, record, false, error)) {
                latch_error(error);
                return false;
            }
            if (record.destination < kObjectTileEnd)
                pending_destinations[(record.destination - 0x8000) / kNativeObjTileBytes] = true;
        }
    }
    std::array<bool, 256> pending_counted{};
    for (int i = 0; i < seed_count; ++i) {
        const SeedCopy& seed = seeds[i];
        if (pending_destinations[seed.destination_tile]) {
            if (!pending_counted[seed.destination_tile]) {
                pending_counted[seed.destination_tile] = true;
                ++result.pending_tiles_unknown;
            }
            continue;
        }
        std::array<std::uint8_t, kNativeObjTileBytes> bytes{};
        NativeObjSource source = NativeObjSource::kUnknown;
        if (!read_source(seed.source_bank, seed.source_address, bytes, source, error)) {
            latch_error(error);
            return false;
        }
        commit_tile(0, seed.destination_tile, bytes,
                    {seed.source, seed.source_bank, seed.source_address, ++presentation_, seed.semantic_owner});
        ++counters_.bootstrap_tiles;
    }
    for (int tile = 0; tile < 256; ++tile) {
        if (suppressed.test(static_cast<std::size_t>(tile)))
            presentation_state_.seed(static_cast<std::uint8_t>(tile), true);
    }
    for (int tile = 0; tile < 16; ++tile) decode_tile(0, static_cast<std::uint8_t>(tile));
    if (seed_count > 0) ++revision_;
    lucent::info("render",
                 "native OBJ bootstrap: {} boot + {} player + {} active-owner tile(s) from {} owner(s) + "
                 "{} NPC tile(s) from {} room type(s); "
                 "{} suppressed player tile(s); {} pending destination(s) remain unknown",
                 result.boot_tiles, result.player_tiles, result.active_owner_tiles, result.active_owners,
                 result.npc_tiles, result.npc_types, result.player_suppressed_tiles, result.pending_tiles_unknown);
    return true;
}

NativeObjAtlasOracle NativeObjAtlas::compare_with_vram(std::span<const std::uint8_t> vram) const {
    NativeObjAtlasOracle oracle;
    oracle.tracker_healthy = healthy_;
    for (int tile_number = 0; tile_number < 256; ++tile_number) {
        const NativeObjTile& native = tiles_[tile_number];
        if (!native.valid) continue;
        ++oracle.valid_tiles;
        const std::size_t offset = static_cast<std::size_t>(tile_number) * kNativeObjTileBytes;
        if (offset + kNativeObjTileBytes > vram.size()) {
            oracle.missing_bytes += kNativeObjTileBytes;
            continue;
        }
        int tile_differences = 0;
        for (int byte = 0; byte < kNativeObjTileBytes; ++byte) {
            ++oracle.compared_bytes;
            if (native.raw[byte] != vram[offset + byte]) ++tile_differences;
        }
        if (tile_differences != 0) {
            ++oracle.differed_tiles;
            oracle.differed_bytes += tile_differences;
        }
    }
    oracle.unknown_tiles = 256 - oracle.valid_tiles;
    return oracle;
}

void NativeObjAtlas::commit_tile(std::uint8_t vram_bank, std::uint8_t tile_number,
                                 std::span<const std::uint8_t, kNativeObjTileBytes> raw,
                                 NativeObjProvenance provenance) {
    const int slot      = static_cast<int>(vram_bank) * 256 + tile_number;
    NativeObjTile& tile = tiles_[slot];
    std::copy(raw.begin(), raw.end(), tile.raw.begin());
    tile.provenance = std::move(provenance);
    tile.valid      = true;

    decode_tile(vram_bank, tile_number);
}

void NativeObjAtlas::decode_tile(std::uint8_t vram_bank, std::uint8_t tile_number) {
    const int slot                = static_cast<int>(vram_bank) * 256 + tile_number;
    const NativeObjTile& tile     = tiles_[slot];
    const bool suppress_presented = vram_bank == 0 && presentation_state_.suppressed(tile_number);

    const int atlas_x = (slot % 16) * 8;
    const int atlas_y = (slot / 16) * 8;
    for (int row = 0; row < 8; ++row) {
        const std::uint8_t low  = tile.valid && !suppress_presented ? tile.raw[row * 2] : 0;
        const std::uint8_t high = tile.valid && !suppress_presented ? tile.raw[row * 2 + 1] : 0;
        for (int column = 0; column < 8; ++column) {
            const int bit = 7 - column;
            decoded_[(atlas_y + row) * kNativeObjAtlasWidth + atlas_x + column] =
                static_cast<std::uint8_t>(((low >> bit) & 1) | (((high >> bit) & 1) << 1));
        }
    }
}

const NativeObjTile& NativeObjAtlas::tile(int vram_bank, std::uint8_t tile_number) const {
    static const NativeObjTile invalid;
    if (vram_bank < 0 || vram_bank > 1) return invalid;
    return tiles_[vram_bank * 256 + tile_number];
}

bool NativeObjAtlas::renderable(int vram_bank, std::uint8_t tile_number) const {
    if (vram_bank < 0 || vram_bank > 1) return false;
    return tile(vram_bank, tile_number).valid || (vram_bank == 0 && presentation_state_.suppressed(tile_number));
}

void NativeObjAtlas::clear_atlas() {
    tiles_.fill({});
    decoded_.fill(0);
    presentation_state_.reset();
    pending_ = {};
    ++revision_;
}

void NativeObjAtlas::latch_error(std::string message) {
    ++counters_.invariant_errors;
    if (healthy_) lucent::error("render", "native OBJ atlas: {}", message);
    healthy_    = false;
    last_error_ = std::move(message);
}

} // namespace ffa::app
