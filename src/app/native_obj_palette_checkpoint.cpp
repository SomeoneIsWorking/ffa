#include "app/native_obj_palette.h"

#include <algorithm>
#include <bitset>
#include <format>

namespace ffa::app {

NativeObjPaletteCheckpoint NativeObjPaletteState::capture_checkpoint() const {
    NativeObjPaletteCheckpoint checkpoint;
    checkpoint.bytes                         = bytes_;
    checkpoint.known_mask                    = known_.to_ullong();
    checkpoint.revision                      = revision_;
    checkpoint.raster_leading_bytes          = raster_leading_bytes_;
    checkpoint.raster_leading_known_mask     = raster_leading_known_.to_ullong();
    checkpoint.raster_transition_bytes       = raster_transition_bytes_;
    checkpoint.raster_transition_known_masks = raster_transition_known_masks_;
    checkpoint.raster_transition_scanlines   = raster_transition_scanlines_;
    checkpoint.raster_transition_count       = raster_transition_count_;
    checkpoint.raster_active                 = raster_transition_count_ != 0 && raster_epoch_ == vblank_epoch_;
    return checkpoint;
}

bool NativeObjPaletteState::validate_checkpoint(const NativeObjPaletteCheckpoint& checkpoint,
                                                std::string& error) const {
    error.clear();
    if (!bound_) {
        error = "native OBJ palette checkpoints require a bound observer";
        return false;
    }
    if (checkpoint.version != kNativeObjPaletteCheckpointVersion) {
        error = std::format("native OBJ palette checkpoint version {} is unsupported (expected {})", checkpoint.version,
                            kNativeObjPaletteCheckpointVersion);
        return false;
    }
    constexpr std::uint64_t kRasterKnownMask = (std::uint64_t{1} << (6 * 8)) - 1;
    const bool transition_count_valid        = checkpoint.raster_transition_count <= kNativeObjRasterTransitionCapacity;
    bool transitions_valid                   = transition_count_valid;
    for (std::size_t transition = 0; transition < checkpoint.raster_transition_count && transitions_valid;
         ++transition) {
        transitions_valid = (checkpoint.raster_transition_known_masks[transition] & ~kRasterKnownMask) == 0 &&
                            checkpoint.raster_transition_scanlines[transition] < 144 &&
                            (transition == 0 || checkpoint.raster_transition_scanlines[transition - 1] <
                                                    checkpoint.raster_transition_scanlines[transition]);
    }
    if ((checkpoint.raster_leading_known_mask & ~kRasterKnownMask) != 0 || !transitions_valid ||
        (checkpoint.raster_active && checkpoint.raster_transition_count == 0)) {
        error = "native OBJ palette checkpoint has invalid raster coverage state";
        return false;
    }
    if (!dx_colours_ && (checkpoint.known_mask != 0 || checkpoint.raster_leading_known_mask != 0 ||
                         checkpoint.raster_transition_count != 0 || checkpoint.raster_active)) {
        error = "DMG native OBJ palette checkpoint contains impossible DX retained state";
        return false;
    }
    return true;
}

void NativeObjPaletteState::restore_validated_checkpoint(const NativeObjPaletteCheckpoint& checkpoint) {
    bytes_                         = checkpoint.bytes;
    known_                         = std::bitset<64>(checkpoint.known_mask);
    raster_leading_bytes_          = checkpoint.raster_leading_bytes;
    raster_leading_known_          = std::bitset<6 * 8>(checkpoint.raster_leading_known_mask);
    raster_transition_bytes_       = checkpoint.raster_transition_bytes;
    raster_transition_known_masks_ = checkpoint.raster_transition_known_masks;
    raster_transition_scanlines_   = checkpoint.raster_transition_scanlines;
    raster_transition_count_       = checkpoint.raster_active ? checkpoint.raster_transition_count : 0;
    vblank_epoch_                  = 0;
    raster_epoch_                  = checkpoint.raster_active ? vblank_epoch_ : 1;
    revision_                      = std::max(revision_, checkpoint.revision) + 1;
    provenance_                    = NativeObjPaletteProvenance::kDxRestoredCheckpoint;
    healthy_                       = true;
    lcdc_effect_active_            = false;
    normal_raster_copy_active_     = false;
    static_rejection_latched_      = false;
    last_error_.clear();
}

bool NativeObjPaletteState::restore_checkpoint(const NativeObjPaletteCheckpoint& checkpoint, std::string& error) {
    if (!validate_checkpoint(checkpoint, error)) return false;
    restore_validated_checkpoint(checkpoint);
    return true;
}

NativeObjPaletteOracle
NativeObjPaletteState::compare_with_palette_ram(std::span<const std::uint8_t> palette_ram) const {
    NativeObjPaletteOracle result;
    result.known_bytes = static_cast<int>(known_.count());
    for (std::size_t index = 0; index < bytes_.size(); ++index) {
        if (!known_.test(index)) {
            ++result.missing_bytes;
            continue;
        }
        if (index >= palette_ram.size()) {
            ++result.missing_bytes;
            continue;
        }
        ++result.compared_bytes;
        if (bytes_[index] != palette_ram[index]) ++result.differed_bytes;
    }
    return result;
}

} // namespace ffa::app
