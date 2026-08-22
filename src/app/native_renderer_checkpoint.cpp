#include "app/native_renderer_checkpoint.h"

#include <algorithm>
#include <array>
#include <bitset>
#include <cstddef>
#include <format>
#include <fstream>
#include <limits>
#include <string_view>
#include <system_error>
#include <type_traits>
#include <utility>
#include <vector>

#include "app/native_renderer_state.h"
#include "core/sha1.h"
#include "gb/machine.h"

namespace ffa::app {
namespace {

constexpr std::array<std::uint8_t, 8> kMagic{'F', 'F', 'A', 'N', 'R', 'C', 'P', '1'};
// Version 2 adds the retained native OBJ palette and raster history. Version 1 sidecars only
// contained atlas and actor state and therefore cannot coherently restore the shipping renderer.
constexpr std::uint32_t kVersion       = 2;
constexpr std::size_t kMaxPayloadBytes = 1024 * 1024;
constexpr std::size_t kMaxSidecarBytes = kMaxPayloadBytes + 256;
constexpr std::size_t kMaxStateBytes   = 64 * 1024 * 1024;
constexpr std::size_t kMaxOwnerBytes   = 128;

class Writer {
  public:
    void byte(std::uint8_t value) { bytes_.push_back(value); }
    void boolean(bool value) { byte(value ? 1 : 0); }

    template <typename Integer> void integer(Integer value) {
        using Unsigned   = std::make_unsigned_t<Integer>;
        Unsigned encoded = static_cast<Unsigned>(value);
        for (std::size_t i = 0; i < sizeof(Integer); ++i) {
            byte(static_cast<std::uint8_t>(encoded & 0xFF));
            encoded >>= 8;
        }
    }

    void bytes(std::span<const std::uint8_t> value) { bytes_.insert(bytes_.end(), value.begin(), value.end()); }

    template <std::size_t Bits> void bits(const std::bitset<Bits>& value) {
        for (std::size_t first = 0; first < Bits; first += 8) {
            std::uint8_t encoded = 0;
            for (std::size_t bit = 0; bit < 8 && first + bit < Bits; ++bit) {
                if (value.test(first + bit)) encoded |= static_cast<std::uint8_t>(1U << bit);
            }
            byte(encoded);
        }
    }

    bool string(std::string_view value, std::string& error) {
        if (value.size() > kMaxOwnerBytes) {
            error = std::format("native renderer checkpoint owner is {} bytes, maximum is {}", value.size(),
                                kMaxOwnerBytes);
            return false;
        }
        integer(static_cast<std::uint16_t>(value.size()));
        const auto* begin = reinterpret_cast<const std::uint8_t*>(value.data());
        bytes_.insert(bytes_.end(), begin, begin + value.size());
        return true;
    }

    const std::vector<std::uint8_t>& data() const { return bytes_; }
    std::vector<std::uint8_t> take() { return std::move(bytes_); }

  private:
    std::vector<std::uint8_t> bytes_;
};

class Reader {
  public:
    explicit Reader(std::span<const std::uint8_t> bytes) : bytes_(bytes) {}

    bool byte(std::uint8_t& value) {
        if (offset_ >= bytes_.size()) return false;
        value = bytes_[offset_++];
        return true;
    }

    bool boolean(bool& value) {
        std::uint8_t encoded = 0;
        if (!byte(encoded) || encoded > 1) return false;
        value = encoded != 0;
        return true;
    }

    template <typename Integer> bool integer(Integer& value) {
        using Unsigned = std::make_unsigned_t<Integer>;
        if (bytes_.size() - offset_ < sizeof(Integer)) return false;
        Unsigned decoded = 0;
        for (std::size_t i = 0; i < sizeof(Integer); ++i)
            decoded |= static_cast<Unsigned>(bytes_[offset_++]) << (i * 8);
        value = static_cast<Integer>(decoded);
        return true;
    }

    bool bytes(std::span<std::uint8_t> value) {
        if (bytes_.size() - offset_ < value.size()) return false;
        std::copy_n(bytes_.begin() + static_cast<std::ptrdiff_t>(offset_), value.size(), value.begin());
        offset_ += value.size();
        return true;
    }

    template <std::size_t Bits> bool bits(std::bitset<Bits>& value) {
        value.reset();
        for (std::size_t first = 0; first < Bits; first += 8) {
            std::uint8_t encoded = 0;
            if (!byte(encoded)) return false;
            for (std::size_t bit = 0; bit < 8 && first + bit < Bits; ++bit)
                value.set(first + bit, (encoded & (1U << bit)) != 0);
        }
        return true;
    }

    bool string(std::string& value) {
        std::uint16_t size = 0;
        if (!integer(size) || size > kMaxOwnerBytes || bytes_.size() - offset_ < size) return false;
        value.assign(reinterpret_cast<const char*>(bytes_.data() + offset_), size);
        offset_ += size;
        return true;
    }

    bool done() const { return offset_ == bytes_.size(); }
    std::size_t remaining() const { return bytes_.size() - offset_; }

  private:
    std::span<const std::uint8_t> bytes_;
    std::size_t offset_ = 0;
};

void encode_selection(Writer& writer, const NativeActorSelectionCheckpoint& selection) {
    writer.integer(selection.metasprite);
    writer.byte(selection.tile_left);
    writer.byte(selection.tile_right);
    writer.byte(selection.attr);
    writer.byte(selection.attr_left);
    writer.byte(selection.attr_right);
    writer.byte(selection.bank);
    writer.byte(selection.entry);
    writer.boolean(selection.valid);
    writer.boolean(selection.observed);
    writer.boolean(selection.attrs_valid);
}

bool decode_selection(Reader& reader, NativeActorSelectionCheckpoint& selection) {
    return reader.integer(selection.metasprite) && reader.byte(selection.tile_left) &&
           reader.byte(selection.tile_right) && reader.byte(selection.attr) && reader.byte(selection.attr_left) &&
           reader.byte(selection.attr_right) && reader.byte(selection.bank) && reader.byte(selection.entry) &&
           reader.boolean(selection.valid) && reader.boolean(selection.observed) &&
           reader.boolean(selection.attrs_valid);
}

void encode_pending_record(Writer& writer, const NativeObjQueueRecordCheckpoint& record) {
    writer.byte(record.zero);
    writer.byte(record.source_bank);
    writer.integer(record.destination);
    writer.integer(record.source_address);
    writer.bytes(record.source_bytes);
    writer.byte(static_cast<std::uint8_t>(record.source));
}

bool decode_pending_record(Reader& reader, NativeObjQueueRecordCheckpoint& record) {
    std::uint8_t source = 0;
    if (!reader.byte(record.zero) || !reader.byte(record.source_bank) || !reader.integer(record.destination) ||
        !reader.integer(record.source_address) || !reader.bytes(record.source_bytes) || !reader.byte(source) ||
        (source != static_cast<std::uint8_t>(NativeObjSource::kRomQueue) &&
         source != static_cast<std::uint8_t>(NativeObjSource::kWramQueue)))
        return false;
    record.source = static_cast<NativeObjSource>(source);
    return true;
}

void encode_counters(Writer& writer, const NativeObjAtlasCounters& counters) {
    writer.integer(counters.vblank_entries);
    writer.integer(counters.continuations);
    writer.integer(counters.records_snapshotted);
    writer.integer(counters.records_consumed);
    writer.integer(counters.rom_records);
    writer.integer(counters.wram_records);
    writer.integer(counters.object_tiles_committed);
    writer.integer(counters.non_object_tiles_ignored);
    writer.integer(counters.bootstrap_tiles);
    writer.integer(counters.empty_drains);
    writer.integer(counters.busy_drains);
    writer.integer(counters.invariant_errors);
    writer.integer(counters.player_tile_events);
    writer.integer(counters.player_suppression_events);
    writer.integer(counters.suppression_presentations);
}

bool decode_counters(Reader& reader, NativeObjAtlasCounters& counters) {
    return reader.integer(counters.vblank_entries) && reader.integer(counters.continuations) &&
           reader.integer(counters.records_snapshotted) && reader.integer(counters.records_consumed) &&
           reader.integer(counters.rom_records) && reader.integer(counters.wram_records) &&
           reader.integer(counters.object_tiles_committed) && reader.integer(counters.non_object_tiles_ignored) &&
           reader.integer(counters.bootstrap_tiles) && reader.integer(counters.empty_drains) &&
           reader.integer(counters.busy_drains) && reader.integer(counters.invariant_errors) &&
           reader.integer(counters.player_tile_events) && reader.integer(counters.player_suppression_events) &&
           reader.integer(counters.suppression_presentations);
}

bool encode_payload(const NativeRendererPresentationCheckpoint& checkpoint, std::vector<std::uint8_t>& payload,
                    std::string& error) {
    Writer writer;
    for (const NativeObjTile& tile : checkpoint.atlas.tiles) {
        writer.boolean(tile.valid);
        writer.bytes(tile.raw);
        writer.byte(static_cast<std::uint8_t>(tile.provenance.source));
        writer.byte(tile.provenance.source_bank);
        writer.integer(tile.provenance.source_address);
        writer.integer(tile.provenance.presentation);
        if (!writer.string(tile.provenance.semantic_owner, error)) return false;
    }
    encode_counters(writer, checkpoint.atlas.counters);
    writer.bits(checkpoint.atlas.tile_presentation.pending_suppressed);
    writer.bits(checkpoint.atlas.tile_presentation.pending_tiles);
    writer.bits(checkpoint.atlas.tile_presentation.suppressed);
    writer.boolean(checkpoint.atlas.pending_drain.valid);
    writer.byte(checkpoint.atlas.pending_drain.count);
    writer.byte(checkpoint.atlas.pending_drain.mutex);
    if (checkpoint.atlas.pending_drain.count > checkpoint.atlas.pending_drain.records.size()) {
        error = std::format("native renderer checkpoint pending OBJ drain has {} records, maximum is {}",
                            checkpoint.atlas.pending_drain.count, checkpoint.atlas.pending_drain.records.size());
        return false;
    }
    for (std::size_t index = 0; index < checkpoint.atlas.pending_drain.count; ++index)
        encode_pending_record(writer, checkpoint.atlas.pending_drain.records[index]);
    writer.integer(checkpoint.atlas.presentation);

    writer.integer(checkpoint.palette.version);
    writer.bytes(checkpoint.palette.bytes);
    writer.integer(checkpoint.palette.known_mask);
    writer.integer(checkpoint.palette.revision);
    writer.bytes(checkpoint.palette.raster_leading_bytes);
    writer.integer(checkpoint.palette.raster_leading_known_mask);
    for (const auto& transition : checkpoint.palette.raster_transition_bytes) writer.bytes(transition);
    for (const std::uint64_t known_mask : checkpoint.palette.raster_transition_known_masks) writer.integer(known_mask);
    writer.bytes(checkpoint.palette.raster_transition_scanlines);
    writer.byte(checkpoint.palette.raster_transition_count);
    writer.boolean(checkpoint.palette.raster_active);

    for (const NativeActorSelectionCheckpoint& selection : checkpoint.actors.selections)
        encode_selection(writer, selection);
    for (const NativeActorSelectionCheckpoint& selection : checkpoint.actors.pending_selections)
        encode_selection(writer, selection);
    writer.bits(checkpoint.actors.pending_slots);
    encode_selection(writer, checkpoint.actors.inflight_selection);
    writer.integer(static_cast<std::int32_t>(checkpoint.actors.inflight_slot));
    writer.integer(checkpoint.actors.calls);

    payload = writer.take();
    return true;
}

bool decode_payload(std::span<const std::uint8_t> payload, NativeRendererPresentationCheckpoint& checkpoint,
                    std::string& error) {
    Reader reader(payload);
    for (NativeObjTile& tile : checkpoint.atlas.tiles) {
        std::uint8_t source = 0;
        if (!reader.boolean(tile.valid) || !reader.bytes(tile.raw) || !reader.byte(source) ||
            source > static_cast<std::uint8_t>(NativeObjSource::kActiveNpcBootstrap) ||
            !reader.byte(tile.provenance.source_bank) || !reader.integer(tile.provenance.source_address) ||
            !reader.integer(tile.provenance.presentation) || !reader.string(tile.provenance.semantic_owner)) {
            error = "native renderer checkpoint has a malformed OBJ tile record";
            return false;
        }
        tile.provenance.source = static_cast<NativeObjSource>(source);
    }
    if (!decode_counters(reader, checkpoint.atlas.counters) ||
        !reader.bits(checkpoint.atlas.tile_presentation.pending_suppressed) ||
        !reader.bits(checkpoint.atlas.tile_presentation.pending_tiles) ||
        !reader.bits(checkpoint.atlas.tile_presentation.suppressed) ||
        !reader.boolean(checkpoint.atlas.pending_drain.valid) || !reader.byte(checkpoint.atlas.pending_drain.count) ||
        !reader.byte(checkpoint.atlas.pending_drain.mutex) ||
        checkpoint.atlas.pending_drain.count > checkpoint.atlas.pending_drain.records.size()) {
        error = "native renderer checkpoint has malformed OBJ atlas state";
        return false;
    }
    for (std::size_t index = 0; index < checkpoint.atlas.pending_drain.count; ++index) {
        if (!decode_pending_record(reader, checkpoint.atlas.pending_drain.records[index])) {
            error = std::format("native renderer checkpoint has malformed pending OBJ record {}", index);
            return false;
        }
    }
    if (!reader.integer(checkpoint.atlas.presentation)) {
        error = "native renderer checkpoint has malformed OBJ presentation serial";
        return false;
    }
    if (!reader.integer(checkpoint.palette.version) || !reader.bytes(checkpoint.palette.bytes) ||
        !reader.integer(checkpoint.palette.known_mask) || !reader.integer(checkpoint.palette.revision) ||
        !reader.bytes(checkpoint.palette.raster_leading_bytes) ||
        !reader.integer(checkpoint.palette.raster_leading_known_mask)) {
        error = "native renderer checkpoint has malformed OBJ palette state";
        return false;
    }
    for (auto& transition : checkpoint.palette.raster_transition_bytes) {
        if (!reader.bytes(transition)) {
            error = "native renderer checkpoint has malformed OBJ raster-transition state";
            return false;
        }
    }
    for (std::uint64_t& known_mask : checkpoint.palette.raster_transition_known_masks) {
        if (!reader.integer(known_mask)) {
            error = "native renderer checkpoint has malformed OBJ raster-transition coverage";
            return false;
        }
    }
    if (!reader.bytes(checkpoint.palette.raster_transition_scanlines) ||
        !reader.byte(checkpoint.palette.raster_transition_count) || !reader.boolean(checkpoint.palette.raster_active)) {
        error = "native renderer checkpoint has malformed OBJ raster presentation state";
        return false;
    }
    for (NativeActorSelectionCheckpoint& selection : checkpoint.actors.selections) {
        if (!decode_selection(reader, selection)) {
            error = "native renderer checkpoint has malformed presented actor state";
            return false;
        }
    }
    for (NativeActorSelectionCheckpoint& selection : checkpoint.actors.pending_selections) {
        if (!decode_selection(reader, selection)) {
            error = "native renderer checkpoint has malformed pending actor state";
            return false;
        }
    }
    std::int32_t inflight_slot = -1;
    if (!reader.bits(checkpoint.actors.pending_slots) ||
        !decode_selection(reader, checkpoint.actors.inflight_selection) || !reader.integer(inflight_slot) ||
        !reader.integer(checkpoint.actors.calls) || !reader.done()) {
        error =
            std::format("native renderer checkpoint actor tail is malformed ({} byte(s) remain)", reader.remaining());
        return false;
    }
    checkpoint.actors.inflight_slot = inflight_slot;
    return true;
}

bool read_file(const std::filesystem::path& path, std::size_t maximum, std::vector<std::uint8_t>& bytes,
               std::string& error) {
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    if (!input) {
        error = std::format("cannot open {}", path.string());
        return false;
    }
    const std::streampos end  = input.tellg();
    const std::streamoff size = static_cast<std::streamoff>(end);
    if (size <= 0 || static_cast<std::uintmax_t>(size) > maximum) {
        error = std::format("{} is {} bytes; expected 1..{}", path.string(), size, maximum);
        return false;
    }
    bytes.resize(static_cast<std::size_t>(size));
    input.seekg(0);
    if (!input.read(reinterpret_cast<char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()))) {
        error = std::format("could not read all {} bytes from {}", bytes.size(), path.string());
        return false;
    }
    return true;
}

bool write_file_atomically(const std::filesystem::path& path, std::span<const std::uint8_t> bytes, std::string& error) {
    std::filesystem::path temporary = path;
    temporary += ".tmp";
    {
        std::ofstream output(temporary, std::ios::binary | std::ios::trunc);
        if (!output) {
            error = std::format("cannot create native renderer checkpoint temporary file {}", temporary.string());
            return false;
        }
        output.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
        output.flush();
        if (!output) {
            error = std::format("could not write all {} native renderer checkpoint bytes to {}", bytes.size(),
                                temporary.string());
            return false;
        }
    }
    std::error_code rename_error;
    std::filesystem::rename(temporary, path, rename_error);
    if (rename_error) {
        std::error_code ignored;
        std::filesystem::remove(temporary, ignored);
        error = std::format("cannot publish native renderer checkpoint {}: {}", path.string(), rename_error.message());
        return false;
    }
    return true;
}

void write_digest(Writer& writer, const Sha1Digest& digest) { writer.bytes(digest); }

bool read_digest(Reader& reader, Sha1Digest& digest) { return reader.bytes(digest); }

} // namespace

std::filesystem::path NativeRendererCheckpointStore::sidecar_path(const std::filesystem::path& state_path) {
    std::filesystem::path result = state_path;
    result += ".ffa-native";
    return result;
}

bool NativeRendererCheckpointStore::write(const std::filesystem::path& state_path,
                                          std::span<const std::uint8_t> executed_rom,
                                          const NativeRendererPresentationCheckpoint& checkpoint,
                                          std::string& error) const {
    if (state_path.empty() || executed_rom.empty()) {
        error = "native renderer checkpoint needs nonempty state and executed-ROM inputs";
        return false;
    }
    std::vector<std::uint8_t> state;
    if (!read_file(state_path, kMaxStateBytes, state, error)) return false;
    std::vector<std::uint8_t> payload;
    if (!encode_payload(checkpoint, payload, error)) return false;
    if (payload.empty() || payload.size() > kMaxPayloadBytes) {
        error = std::format("native renderer checkpoint payload is {} bytes, maximum is {}", payload.size(),
                            kMaxPayloadBytes);
        return false;
    }

    Writer writer;
    writer.bytes(kMagic);
    writer.integer(kVersion);
    writer.integer(static_cast<std::uint64_t>(executed_rom.size()));
    write_digest(writer, sha1(executed_rom));
    writer.integer(static_cast<std::uint64_t>(state.size()));
    write_digest(writer, sha1(state));
    writer.integer(static_cast<std::uint64_t>(payload.size()));
    write_digest(writer, sha1(payload));
    writer.bytes(payload);
    return write_file_atomically(sidecar_path(state_path), writer.data(), error);
}

bool NativeRendererCheckpointStore::read(const std::filesystem::path& state_path,
                                         std::span<const std::uint8_t> executed_rom,
                                         NativeRendererPresentationCheckpoint& checkpoint, std::string& error) const {
    if (state_path.empty() || executed_rom.empty()) {
        error = "native renderer checkpoint needs nonempty state and executed-ROM inputs";
        return false;
    }
    std::vector<std::uint8_t> state;
    if (!read_file(state_path, kMaxStateBytes, state, error)) return false;
    const std::filesystem::path sidecar = sidecar_path(state_path);
    std::vector<std::uint8_t> encoded;
    if (!read_file(sidecar, kMaxSidecarBytes, encoded, error)) {
        error += "; enhanced rendering cannot restore a legacy state without its native sidecar";
        return false;
    }

    Reader reader(encoded);
    std::array<std::uint8_t, kMagic.size()> magic{};
    std::uint32_t version  = 0;
    std::uint64_t rom_size = 0, state_size = 0, payload_size = 0;
    Sha1Digest rom_digest{}, state_digest{}, payload_digest{};
    if (!reader.bytes(magic) || magic != kMagic || !reader.integer(version)) {
        error = std::format("{} is not a native renderer checkpoint", sidecar.string());
        return false;
    }
    if (version != kVersion) {
        error = std::format("{} uses native renderer checkpoint version {}, expected {}", sidecar.string(), version,
                            kVersion);
        return false;
    }
    if (!reader.integer(rom_size) || !read_digest(reader, rom_digest) || !reader.integer(state_size) ||
        !read_digest(reader, state_digest) || !reader.integer(payload_size) || !read_digest(reader, payload_digest) ||
        payload_size == 0 || payload_size > kMaxPayloadBytes || payload_size != reader.remaining()) {
        error = std::format("{} has a malformed native renderer checkpoint header", sidecar.string());
        return false;
    }
    if (rom_size != executed_rom.size() || rom_digest != sha1(executed_rom)) {
        error = std::format("{} belongs to a different executed ROM", sidecar.string());
        return false;
    }
    if (state_size != state.size() || state_digest != sha1(state)) {
        error = std::format("{} does not match the exact SameBoy state {}", sidecar.string(), state_path.string());
        return false;
    }

    std::vector<std::uint8_t> payload(static_cast<std::size_t>(payload_size));
    if (!reader.bytes(payload) || payload_digest != sha1(payload)) {
        error = std::format("{} has a corrupt native renderer payload", sidecar.string());
        return false;
    }
    NativeRendererPresentationCheckpoint decoded;
    if (!decode_payload(payload, decoded, error)) {
        error = std::format("{}: {}", sidecar.string(), error);
        return false;
    }
    checkpoint = std::move(decoded);
    return true;
}

NativeRendererCheckpoint::NativeRendererCheckpoint(gb::Machine& machine, NativeRendererState& renderer,
                                                   std::span<const std::uint8_t> executed_rom)
    : machine_(machine), renderer_(renderer), rom_(executed_rom) {}

bool NativeRendererCheckpoint::save(const std::filesystem::path& state_path, std::string& error) const {
    if (!renderer_.bound()) {
        error = "native renderer state must be bound before checkpoint save";
        return false;
    }
    NativeRendererPresentationCheckpoint checkpoint;
    if (!renderer_.atlas().capture_checkpoint(checkpoint.atlas, error) ||
        !renderer_.actor_state().capture_checkpoint(checkpoint.actors, error))
        return false;
    if (!renderer_.palette_state().healthy()) {
        error =
            std::format("cannot checkpoint unhealthy native OBJ palette: {}", renderer_.palette_state().last_error());
        return false;
    }
    checkpoint.palette = renderer_.palette_state().capture_checkpoint();
    if (!renderer_.palette_state().validate_checkpoint(checkpoint.palette, error)) return false;
    if (!machine_.save_state(state_path, error)) return false;
    return store_.write(state_path, rom_, checkpoint, error);
}

bool NativeRendererCheckpoint::load(const std::filesystem::path& state_path, std::string& error) {
    if (!renderer_.bound()) {
        error = "native renderer state must be bound before checkpoint load";
        return false;
    }
    NativeRendererPresentationCheckpoint checkpoint;
    if (!store_.read(state_path, rom_, checkpoint, error) ||
        !renderer_.atlas().validate_checkpoint(checkpoint.atlas, error) ||
        !renderer_.palette_state().validate_checkpoint(checkpoint.palette, error) ||
        !renderer_.actor_state().validate_checkpoint(checkpoint.actors, error))
        return false;
    if (!machine_.load_state(state_path, error)) return false;
    renderer_.atlas().restore_checkpoint(checkpoint.atlas);
    renderer_.palette_state().restore_validated_checkpoint(checkpoint.palette);
    renderer_.actor_state().restore_checkpoint(checkpoint.actors);
    return true;
}

} // namespace ffa::app
