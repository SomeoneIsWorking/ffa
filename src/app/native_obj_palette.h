// Reconstructs OBJ colours from the game's semantic palette-loader inputs.
//
// DMG colours come from the WRAM mirrors maintained by the game. DX colours come from the
// executed DX image and the live loader selectors in WRAM. Neither path reads CGB palette RAM,
// PPU registers, VRAM, or OAM.
#pragma once

#include <array>
#include <bitset>
#include <cstdint>
#include <span>
#include <string>

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

enum class NativeObjPaletteProvenance : std::uint8_t {
    kNone,
    kDmgWramMirrors,
    kDxSemanticBootstrap,
    kDxObservedCopies,
    kDxRestoredCheckpoint,
};

inline constexpr std::size_t kNativeObjRasterTransitionCapacity = 16;

struct NativeObjRasterTransition {
    std::uint8_t first_scanline = 0;
    std::uint8_t last_scanline  = 0;
    std::array<float, 6 * 4 * 3> rgb{};
    bool observed = false;
};

// The DX LCDC effect can replace palettes 0-5 at any of the effect buffer's 16 scanline entries.
// A renderer that supports it must select the latest transition using the actor fragment's
// original 160x144 Game Boy presentation Y, not its transformed HD-2D framebuffer Y. Palettes 6-7
// remain in NativeObjPalette::rgb. `leading_rgb` is the state before the first transition.
struct NativeObjRasterPresentation {
    std::array<float, 6 * 4 * 3> leading_rgb{};
    std::array<NativeObjRasterTransition, kNativeObjRasterTransitionCapacity> transitions{};
    std::uint8_t transition_count = 0;
    bool active                   = false;
};

struct NativeObjPalette {
    // Eight OBJ palettes, four colours per palette, RGB triples.
    std::array<float, 8 * 4 * 3> rgb{};

    NativeObjPaletteProvenance provenance = NativeObjPaletteProvenance::kNone;
    std::uint8_t covered_palette_mask     = 0;
    std::uint8_t object_selector          = 0;
    bool palette5_overridden              = false;
    bool static_palette_exact             = true;
    bool raster_effects_covered           = true;
    NativeObjRasterPresentation raster;
};

inline constexpr std::uint32_t kNativeObjPaletteCheckpointVersion = 2;

// Serializable companion state for a SameBoy save state. Retained palette branches have no
// stateless answer, so a native save state must preserve the bytes already presented by earlier
// semantic copy operations. This contains no hardware palette-RAM sample.
struct NativeObjPaletteCheckpoint {
    std::uint32_t version = kNativeObjPaletteCheckpointVersion;
    std::array<std::uint8_t, 64> bytes{};
    std::uint64_t known_mask = 0;
    std::uint64_t revision   = 0;
    std::array<std::uint8_t, 6 * 8> raster_leading_bytes{};
    std::uint64_t raster_leading_known_mask = 0;
    std::array<std::array<std::uint8_t, 6 * 8>, kNativeObjRasterTransitionCapacity> raster_transition_bytes{};
    std::array<std::uint64_t, kNativeObjRasterTransitionCapacity> raster_transition_known_masks{};
    std::array<std::uint8_t, kNativeObjRasterTransitionCapacity> raster_transition_scanlines{};
    std::uint8_t raster_transition_count = 0;
    bool raster_active                   = false;
};

struct NativeObjPaletteOracle {
    int known_bytes    = 0;
    int compared_bytes = 0;
    int missing_bytes  = 0;
    int differed_bytes = 0;

    bool passed() const {
        return known_bytes == 64 && compared_bytes == 64 && missing_bytes == 0 && differed_bytes == 0;
    }
};

enum class NativeObjStaticPaletteStatus : std::uint8_t {
    kReady,
    kRasterUnsupportedFirst,
    kRasterUnsupportedRepeat,
    kUnavailableFirst,
    kUnavailableRepeat,
};

// Stateful observer for the actual DX palette presentation operations. The normal selector block,
// every four-byte copyPalette call, and the raster writer are observed at their executed bank-$17
// boundaries. A branch that deliberately performs no copy therefore retains native bytes exactly
// as the guest does. Palette RAM is accepted only by compare_with_palette_ram(), the diagnostic
// falsifier.
class NativeObjPaletteState {
  public:
    NativeObjPaletteState()                                        = default;
    NativeObjPaletteState(const NativeObjPaletteState&)            = delete;
    NativeObjPaletteState& operator=(const NativeObjPaletteState&) = delete;
    NativeObjPaletteState(NativeObjPaletteState&&)                 = delete;
    NativeObjPaletteState& operator=(NativeObjPaletteState&&)      = delete;

    bool bind(gb::Machine& machine, std::span<const std::uint8_t> executed_image, bool dx_colours, std::string& error);

    // Power-on has no prior semantic copy history. Leave bytes unknown until the ROM executes its
    // loaders instead of predicting future presentation from reset WRAM.
    void reset_for_power_on();

    // Bootstrap is exact only when the current state names complete sources for all palettes.
    // Retained/partial legacy states require a matching checkpoint instead.
    bool reset_and_seed(std::span<const std::uint8_t> wram, std::string& error);
    bool resolve(std::span<const std::uint8_t> wram, NativeObjPalette& out, std::string& error) const;

    // Gate for the raster-capable shipping renderer. Missing semantic history reports once per
    // unavailable interval; an exact raster timeline is accepted and published.
    NativeObjStaticPaletteStatus resolve_presentable(std::span<const std::uint8_t> wram, NativeObjPalette& out,
                                                     std::string& error);

    // Gate for static-only tools/renderers whose one uniform palette cannot represent the DX
    // raster timeline. Unsupported/unavailable intervals report once, then return a quiet repeat
    // status until an exact static palette becomes available again. `out` is unchanged on rejection.
    NativeObjStaticPaletteStatus resolve_static(std::span<const std::uint8_t> wram, NativeObjPalette& out,
                                                std::string& error);

    NativeObjPaletteCheckpoint capture_checkpoint() const;
    bool validate_checkpoint(const NativeObjPaletteCheckpoint& checkpoint, std::string& error) const;
    bool restore_checkpoint(const NativeObjPaletteCheckpoint& checkpoint, std::string& error);
    void restore_validated_checkpoint(const NativeObjPaletteCheckpoint& checkpoint);
    NativeObjPaletteOracle compare_with_palette_ram(std::span<const std::uint8_t> palette_ram) const;

    std::uint64_t revision() const { return revision_; }
    bool healthy() const { return healthy_; }
    const std::string& last_error() const { return last_error_; }

  private:
    void observe_selector_block();
    void observe_copy4();
    void observe_raster();
    void observe_normal_raster_begin();
    void observe_normal_raster_end();
    void observe_lcdc_effect_begin();
    void observe_lcdc_effect_end();
    void observe_vblank();
    void freeze_raster_leading();
    void record_raster_transition();
    bool apply_rom_copy(std::uint16_t source, std::size_t destination, std::size_t count);
    void fail(std::string error);
    void clear();

    gb::Machine* machine_ = nullptr;
    std::span<const std::uint8_t> image_;
    std::array<std::uint8_t, 64> bytes_{};
    std::bitset<64> known_;
    std::array<std::uint8_t, 6 * 8> raster_leading_bytes_{};
    std::bitset<6 * 8> raster_leading_known_;
    std::array<std::array<std::uint8_t, 6 * 8>, kNativeObjRasterTransitionCapacity> raster_transition_bytes_{};
    std::array<std::uint64_t, kNativeObjRasterTransitionCapacity> raster_transition_known_masks_{};
    std::array<std::uint8_t, kNativeObjRasterTransitionCapacity> raster_transition_scanlines_{};
    std::uint8_t raster_transition_count_  = 0;
    std::uint8_t lcdc_effect_scanline_     = 0;
    std::uint64_t vblank_epoch_            = 0;
    std::uint64_t raster_epoch_            = 0;
    std::uint64_t revision_                = 0;
    NativeObjPaletteProvenance provenance_ = NativeObjPaletteProvenance::kNone;
    bool dx_colours_                       = false;
    bool bound_                            = false;
    bool healthy_                          = true;
    bool lcdc_effect_active_               = false;
    bool normal_raster_copy_active_        = false;
    bool static_rejection_latched_         = false;
    std::string last_error_;
};

// Stateless bootstrap retained for tools and initial states. Shipping gameplay should use
// NativeObjPaletteState so partial and retained updates preserve prior semantic presentation.
bool build_native_obj_palette(std::span<const std::uint8_t> executed_image, std::span<const std::uint8_t> wram,
                              bool dx_colours, NativeObjPalette& out, std::string& error);

} // namespace ffa::app
