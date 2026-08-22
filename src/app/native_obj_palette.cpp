#include "app/native_obj_palette.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <format>
#include <string_view>
#include <utility>

#include "core/gbc_colour.h"
#include "gb/machine.h"

namespace ffa::app {
namespace {

constexpr std::size_t kRomBankSize = 0x4000;
constexpr int kDxPaletteBank       = 0x17;

constexpr std::size_t kDmgObp0Offset          = 0x00AB; // wVideoOBP0, $c0ab
constexpr std::size_t kDmgObp1Offset          = 0x00AC; // wVideoOBP1, $c0ac
constexpr std::size_t kSpecialStateOffset     = 0x04D4; // $c4d4
constexpr std::size_t kEquippedWeaponOffset   = 0x16E9; // wEquippedWeapon, $d6e9
constexpr std::size_t kEquippedArmorOffset    = 0x16EC; // wEquippedArmor, $d6ec
constexpr std::size_t kStatusStateOffset      = 0x17C0; // $d7c0
constexpr std::size_t kPalette5FlagsOffset    = 0x17D0; // $d7d0
constexpr std::size_t kScriptBackupOffset     = 0x186E; // $d86e
constexpr std::size_t kBackgroundStateOffset  = 0x1C00; // $dc00
constexpr std::size_t kObjectSelectorOffset   = 0x1C01; // $dc01
constexpr std::size_t kLcdcEffectBufferOffset = 0x13A0; // wLCDCEffectBuffer, $d3a0
constexpr std::size_t kLcdcEffectIndexOffset  = 0x13E2; // wLCDCEffectIndex, $d3e2

constexpr std::uint16_t kLookupBase        = 0x7C00;
constexpr std::uint16_t kWeaponPaletteBase = 0x7D00;
constexpr std::uint16_t kPalette5TableBase = 0x7E00;
constexpr std::uint16_t kPalette5DataBase  = 0x7F00;

constexpr std::uint16_t kSelectorBlockCopy = 0x4029;
constexpr std::uint16_t kRasterCopy        = 0x7A60;
constexpr std::uint16_t kPaletteCopy4      = 0x7D10;
constexpr std::uint16_t kVblankEntry       = 0x0040;
constexpr std::uint16_t kLcdcEffectBegin   = 0x400A;
constexpr std::uint16_t kLcdcEffectEnd     = 0x4031;
constexpr std::uint16_t kNormalRasterBegin = 0x7AAA;
constexpr std::uint16_t kNormalRasterEnd   = 0x7AAD;
constexpr int kLcdcEffectBank              = 0x13;

constexpr std::array<std::uint8_t, 8> kSelectorBlockSignature{0x01, 0x6A, 0xFF, 0x7B, 0xF6, 0x80, 0x02, 0x01};
constexpr std::array<std::uint8_t, 9> kRasterCopySignature{0x1E, 0x00, 0x26, 0x7A, 0x6F, 0xE5, 0xCD, 0x40, 0x7A};
constexpr std::array<std::uint8_t, 8> kPaletteCopy4Signature{0xC5, 0xE1, 0x01, 0x6A, 0xFF, 0xF0, 0x41, 0xE6};
constexpr std::array<std::uint8_t, 8> kLcdcEffectSignature{0xFA, 0xE2, 0xD3, 0x87, 0x87, 0x5F, 0x16, 0x00};
constexpr std::array<std::uint8_t, 7> kNormalRasterSignature{0xCD, 0x0A, 0x40, 0xC9, 0x3E, 0x80, 0xCD};

bool bank_image_bytes(std::span<const std::uint8_t> image, int bank, std::uint16_t address, std::size_t count,
                      std::span<const std::uint8_t>& bytes) {
    if (address < 0x4000 || address >= 0x8000 || count > 0x8000 - address) return false;
    const std::size_t offset = static_cast<std::size_t>(bank) * kRomBankSize + (address - 0x4000);
    if (offset > image.size() || count > image.size() - offset) return false;
    bytes = image.subspan(offset, count);
    return true;
}

bool image_bytes(std::span<const std::uint8_t> image, std::uint16_t address, std::size_t count,
                 std::span<const std::uint8_t>& bytes) {
    return bank_image_bytes(image, kDxPaletteBank, address, count, bytes);
}

bool image_byte(std::span<const std::uint8_t> image, std::uint16_t address, std::uint8_t& value) {
    std::span<const std::uint8_t> bytes;
    if (!image_bytes(image, address, 1, bytes)) return false;
    value = bytes.front();
    return true;
}

template <std::size_t Size>
bool image_signature(std::span<const std::uint8_t> image, std::uint16_t address,
                     const std::array<std::uint8_t, Size>& expected) {
    std::span<const std::uint8_t> actual;
    return image_bytes(image, address, expected.size(), actual) &&
           std::equal(expected.begin(), expected.end(), actual.begin());
}

template <std::size_t Size>
bool bank_image_signature(std::span<const std::uint8_t> image, int bank, std::uint16_t address,
                          const std::array<std::uint8_t, Size>& expected) {
    std::span<const std::uint8_t> actual;
    return bank_image_bytes(image, bank, address, expected.size(), actual) &&
           std::equal(expected.begin(), expected.end(), actual.begin());
}

bool copy_palette(std::span<const std::uint8_t> image, std::uint16_t source, std::size_t destination,
                  std::array<std::uint8_t, 64>& palette, std::string_view label, std::string& error) {
    std::span<const std::uint8_t> bytes;
    if (!image_bytes(image, source, 8, bytes)) {
        error =
            std::format("executed image has {} bytes, too few for {} at bank $17:${:04x}", image.size(), label, source);
        return false;
    }
    std::copy(bytes.begin(), bytes.end(), palette.begin() + static_cast<std::ptrdiff_t>(destination));
    return true;
}

void convert_dmg(std::uint8_t mapping, std::span<float, 12> output) {
    for (int colour = 0; colour < 4; ++colour) {
        const int shade                                  = (mapping >> (colour * 2)) & 3;
        const float value                                = 1.0f - static_cast<float>(shade) * 0.30f;
        output[static_cast<std::size_t>(colour) * 3 + 0] = value * 0.94f;
        output[static_cast<std::size_t>(colour) * 3 + 1] = value;
        output[static_cast<std::size_t>(colour) * 3 + 2] = value * 0.86f;
    }
}

void convert_dx(const std::array<std::uint8_t, 64>& bytes, std::array<float, 96>& output) {
    for (std::size_t colour = 0; colour < 32; ++colour) {
        const unsigned value = bytes[colour * 2] | static_cast<unsigned>(bytes[colour * 2 + 1]) << 8;
        core::gbc_correct(value & 0x1F, (value >> 5) & 0x1F, (value >> 10) & 0x1F, &output[colour * 3]);
    }
}

void convert_dx_palette(std::span<const std::uint8_t, 8> bytes, std::span<float, 12> output) {
    for (std::size_t colour = 0; colour < 4; ++colour) {
        const unsigned value = bytes[colour * 2] | static_cast<unsigned>(bytes[colour * 2 + 1]) << 8;
        core::gbc_correct(value & 0x1F, (value >> 5) & 0x1F, (value >> 10) & 0x1F, &output[colour * 3]);
    }
}

bool require_wram(std::span<const std::uint8_t> wram, std::size_t last_offset, std::string& error) {
    if (wram.size() > last_offset) return true;
    error = std::format("direct WRAM has {} bytes, too few for native OBJ palette state through offset ${:04x}",
                        wram.size(), last_offset);
    return false;
}

bool normal_armor_source(std::span<const std::uint8_t> image, std::span<const std::uint8_t> wram, std::uint16_t& source,
                         std::string& error) {
    std::uint8_t first              = 0;
    const std::uint16_t item_lookup = static_cast<std::uint16_t>(kLookupBase + wram[kEquippedArmorOffset]);
    if (!image_byte(image, item_lookup, first)) {
        error = std::format("executed image has {} bytes, too few for equipped-armor lookup at bank $17:${:04x}",
                            image.size(), item_lookup);
        return false;
    }
    // $17:$7955 preloads A from this address, but copyPalette at $7d10 takes its source from
    // BC->HL. The preload does not add another level of indirection: BC still names $7c00+first.
    source = static_cast<std::uint16_t>(kLookupBase + first);
    return true;
}

bool substituted_armor_source(std::uint8_t first, std::uint16_t& source) {
    source = static_cast<std::uint16_t>(kLookupBase + first);
    return true;
}

bool palette0_source(std::span<const std::uint8_t> image, std::span<const std::uint8_t> wram, std::uint16_t& source,
                     std::string& error) {
    const std::uint8_t special = static_cast<std::uint8_t>(wram[kSpecialStateOffset] & 0xFC);
    if (special == 0x10) {
        source = 0x7BD0;
        return true;
    }
    if (special == 0x50) return normal_armor_source(image, wram, source, error);

    const std::uint8_t status = wram[kStatusStateOffset];
    if (status == 1) {
        error = "DX status state $01 updates only four palette-0 bytes from bank $17:$7c98 and retains the other "
                "four; stateless native reconstruction is unavailable";
        return false;
    }
    if (status == 4) return substituted_armor_source(0xA0, source);
    if (status == 8) return substituted_armor_source(0xA8, source);

    const std::uint8_t script = wram[kScriptBackupOffset];
    if (script == 0x0C || script == 0x0D || script == 0x0E) return substituted_armor_source(0xD0, source);
    if (script == 0x00 || script == 0x02 || script == 0x04 || script == 0x0F)
        return normal_armor_source(image, wram, source, error);

    error = std::format("DX script backup state ${:02x} retains the previous palette 0; stateless native "
                        "reconstruction is unavailable",
                        script);
    return false;
}

bool build_dx_bytes(std::span<const std::uint8_t> image, std::span<const std::uint8_t> wram, NativeObjPalette& built,
                    std::array<std::uint8_t, 64>& bytes, std::string& error) {
    std::uint16_t source = 0;
    if (!palette0_source(image, wram, source, error) ||
        !copy_palette(image, source, 0, bytes, "DX OBJ palette 0", error))
        return false;

    std::uint8_t weapon_offset        = 0;
    const std::uint16_t weapon_lookup = static_cast<std::uint16_t>(kLookupBase + wram[kEquippedWeaponOffset]);
    if (!image_byte(image, weapon_lookup, weapon_offset)) {
        error = std::format("executed image has {} bytes, too few for equipped-weapon lookup at "
                            "bank $17:${:04x}",
                            image.size(), weapon_lookup);
        return false;
    }
    source = static_cast<std::uint16_t>(kWeaponPaletteBase + weapon_offset);
    if (!copy_palette(image, source, 8, bytes, "DX OBJ palette 1", error)) return false;

    built.object_selector = wram[kObjectSelectorOffset];
    source                = static_cast<std::uint16_t>(0x4100 + static_cast<unsigned>(built.object_selector) * 0x20);
    std::span<const std::uint8_t> middle;
    if (!image_bytes(image, source, 32, middle)) {
        error = std::format("executed image has {} bytes, too few for DX OBJ palettes 2-5 selector ${:02x} "
                            "at bank $17:${:04x}",
                            image.size(), built.object_selector, source);
        return false;
    }
    std::copy(middle.begin(), middle.end(), bytes.begin() + 16);
    if (!copy_palette(image, 0x7FF0, 48, bytes, "DX OBJ palette 6", error) ||
        !copy_palette(image, 0x7FF8, 56, bytes, "DX OBJ palette 7", error))
        return false;

    const std::uint8_t background_state = wram[kBackgroundStateOffset];
    const std::uint8_t flags            = wram[kPalette5FlagsOffset];
    if (background_state == 0 || flags != 0) {
        const std::uint8_t lookup_index = background_state == 0 ? 0 : flags;
        std::uint8_t palette_offset     = 0;
        const std::uint16_t lookup      = static_cast<std::uint16_t>(kPalette5TableBase + lookup_index);
        if (!image_byte(image, lookup, palette_offset)) {
            error = std::format("executed image has {} bytes, too few for DX palette-5 override lookup at "
                                "bank $17:${:04x}",
                                image.size(), lookup);
            return false;
        }
        source = static_cast<std::uint16_t>(kPalette5DataBase + palette_offset);
        if (!copy_palette(image, source, 40, bytes, "DX OBJ palette-5 override", error)) return false;
        built.palette5_overridden = true;
    }
    return true;
}

} // namespace

bool build_native_obj_palette(std::span<const std::uint8_t> executed_image, std::span<const std::uint8_t> wram,
                              bool dx_colours, NativeObjPalette& out, std::string& error) {
    error.clear();
    NativeObjPalette built;
    if (!dx_colours) {
        if (!require_wram(wram, kDmgObp1Offset, error)) return false;
        for (std::size_t slot = 0; slot < 8; ++slot) {
            const std::uint8_t mapping = wram[(slot & 1) == 0 ? kDmgObp0Offset : kDmgObp1Offset];
            convert_dmg(mapping, std::span<float, 12>(built.rgb.data() + slot * 12, 12));
        }
        built.provenance             = NativeObjPaletteProvenance::kDmgWramMirrors;
        built.covered_palette_mask   = 0xFF;
        built.raster_effects_covered = true;
        out                          = built;
        return true;
    }

    if (!require_wram(wram, kObjectSelectorOffset, error)) return false;
    std::array<std::uint8_t, 64> bytes{};
    if (!build_dx_bytes(executed_image, wram, built, bytes, error)) return false;
    convert_dx(bytes, built.rgb);
    built.provenance             = NativeObjPaletteProvenance::kDxSemanticBootstrap;
    built.covered_palette_mask   = 0xFF;
    built.raster_effects_covered = true;
    out                          = built;
    return true;
}

bool NativeObjPaletteState::bind(gb::Machine& machine, std::span<const std::uint8_t> executed_image, bool dx_colours,
                                 std::string& error) {
    error.clear();
    if (bound_) {
        error = "native OBJ palette observer is already bound";
        return false;
    }
    if (dx_colours && executed_image.size() < static_cast<std::size_t>(kDxPaletteBank + 1) * kRomBankSize) {
        error = std::format("native DX OBJ palette observer needs bank $17, but the executed image has {} bytes",
                            executed_image.size());
        return false;
    }
    if (dx_colours && (!image_signature(executed_image, kSelectorBlockCopy, kSelectorBlockSignature) ||
                       !image_signature(executed_image, kRasterCopy, kRasterCopySignature) ||
                       !image_signature(executed_image, kPaletteCopy4, kPaletteCopy4Signature) ||
                       !bank_image_signature(executed_image, kLcdcEffectBank, kLcdcEffectBegin, kLcdcEffectSignature) ||
                       !image_signature(executed_image, kNormalRasterBegin, kNormalRasterSignature))) {
        error = "executed DX image does not match the native OBJ palette observer's bank-$17 copy boundaries";
        return false;
    }

    machine_    = &machine;
    image_      = executed_image;
    dx_colours_ = dx_colours;
    bound_      = true;
    if (dx_colours_) {
        machine.watch_execute(kSelectorBlockCopy, [this] { observe_selector_block(); });
        machine.watch_execute(kPaletteCopy4, [this] { observe_copy4(); });
        machine.watch_execute(kRasterCopy, [this] { observe_raster(); });
        machine.watch_execute(kLcdcEffectBegin, [this] { observe_lcdc_effect_begin(); });
        machine.watch_execute(kLcdcEffectEnd, [this] { observe_lcdc_effect_end(); });
        machine.watch_execute(kNormalRasterBegin, [this] { observe_normal_raster_begin(); });
        machine.watch_execute(kNormalRasterEnd, [this] { observe_normal_raster_end(); });
        machine.watch_execute(kVblankEntry, [this] { observe_vblank(); });
    }
    return true;
}

void NativeObjPaletteState::reset_for_power_on() { clear(); }

void NativeObjPaletteState::clear() {
    bytes_.fill(0);
    known_.reset();
    raster_leading_bytes_.fill(0);
    raster_leading_known_.reset();
    for (auto& transition : raster_transition_bytes_) transition.fill(0);
    raster_transition_known_masks_.fill(0);
    raster_transition_scanlines_.fill(0);
    raster_transition_count_   = 0;
    lcdc_effect_scanline_      = 0;
    vblank_epoch_              = 0;
    raster_epoch_              = 0;
    provenance_                = NativeObjPaletteProvenance::kNone;
    healthy_                   = true;
    lcdc_effect_active_        = false;
    normal_raster_copy_active_ = false;
    static_rejection_latched_  = false;
    last_error_.clear();
    ++revision_;
}

bool NativeObjPaletteState::reset_and_seed(std::span<const std::uint8_t> wram, std::string& error) {
    error.clear();
    if (!bound_) {
        error = "native OBJ palette observer is not bound";
        return false;
    }
    clear();
    if (!dx_colours_) return true;
    if (!require_wram(wram, kObjectSelectorOffset, error)) return false;

    NativeObjPalette metadata;
    std::array<std::uint8_t, 64> seeded{};
    if (!build_dx_bytes(image_, wram, metadata, seeded, error)) {
        last_error_ = error;
        return false;
    }
    bytes_ = seeded;
    known_.set();
    provenance_ = NativeObjPaletteProvenance::kDxSemanticBootstrap;
    ++revision_;
    return true;
}

void NativeObjPaletteState::fail(std::string error) {
    if (!healthy_) return;
    healthy_    = false;
    last_error_ = std::move(error);
}

bool NativeObjPaletteState::apply_rom_copy(std::uint16_t source, std::size_t destination, std::size_t count) {
    if (!healthy_) return false;
    if (destination > bytes_.size() || count > bytes_.size() - destination) {
        fail(std::format("DX OBJ palette copy targets byte {} + {}, outside the 64-byte palette", destination, count));
        return false;
    }
    std::span<const std::uint8_t> source_bytes;
    if (!image_bytes(image_, source, count, source_bytes)) {
        fail(std::format("DX OBJ palette copy reads bank $17:${:04x} + {}, outside the executed image", source, count));
        return false;
    }
    std::copy(source_bytes.begin(), source_bytes.end(), bytes_.begin() + static_cast<std::ptrdiff_t>(destination));
    for (std::size_t index = 0; index < count; ++index) known_.set(destination + index);
    // Normal loader writes before the first scanline transition change the leading colours. A
    // normal-loader transition freezes that state before its first individual four-byte copy.
    if (raster_transition_count_ == 0 && !normal_raster_copy_active_ && destination < raster_leading_bytes_.size()) {
        const std::size_t leading_count =
            std::min(count, static_cast<std::size_t>(raster_leading_bytes_.size() - destination));
        std::copy_n(source_bytes.begin(), leading_count,
                    raster_leading_bytes_.begin() + static_cast<std::ptrdiff_t>(destination));
        for (std::size_t index = 0; index < leading_count; ++index) raster_leading_known_.set(destination + index);
    }
    provenance_ = NativeObjPaletteProvenance::kDxObservedCopies;
    ++revision_;
    return true;
}

void NativeObjPaletteState::observe_selector_block() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kDxPaletteBank) return;
    const gb::Machine::Registers registers = machine_->registers();
    const std::size_t destination          = registers.de & 0xFF;
    if (destination != 0x10) {
        fail(std::format("DX selector block reached $17:$4029 with destination ${:02x}, expected $10", destination));
        return;
    }
    apply_rom_copy(registers.hl, destination, 32);
}

void NativeObjPaletteState::observe_copy4() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kDxPaletteBank) return;
    const gb::Machine::Registers registers = machine_->registers();
    apply_rom_copy(registers.bc, registers.de & 0xFF, 4);
}

void NativeObjPaletteState::observe_vblank() {
    if (!healthy_ || !dx_colours_) return;
    ++vblank_epoch_;
    raster_transition_count_   = 0;
    raster_epoch_              = 0;
    lcdc_effect_active_        = false;
    normal_raster_copy_active_ = false;
    for (std::size_t index = 0; index < raster_leading_bytes_.size(); ++index) {
        raster_leading_bytes_[index] = bytes_[index];
        raster_leading_known_.set(index, known_.test(index));
    }
}

void NativeObjPaletteState::freeze_raster_leading() {
    if (raster_transition_count_ != 0) return;
    for (std::size_t index = 0; index < raster_leading_bytes_.size(); ++index) {
        raster_leading_bytes_[index] = bytes_[index];
        raster_leading_known_.set(index, known_.test(index));
    }
}

void NativeObjPaletteState::observe_lcdc_effect_begin() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kLcdcEffectBank) return;
    const std::span<const std::uint8_t> wram = machine_->wram();
    if (wram.size() <= kLcdcEffectIndexOffset) {
        fail(std::format("DX LCDC effect needs WRAM through ${:04x}, but only {} bytes are available",
                         kLcdcEffectIndexOffset, wram.size()));
        return;
    }
    const std::uint8_t index = wram[kLcdcEffectIndexOffset];
    if (index >= kNativeObjRasterTransitionCapacity) {
        fail(std::format("DX LCDC effect index ${:02x} exceeds the {}-entry semantic effect buffer", index,
                         kNativeObjRasterTransitionCapacity));
        return;
    }
    lcdc_effect_scanline_ = wram[kLcdcEffectBufferOffset + static_cast<std::size_t>(index) * 4];
    if (lcdc_effect_scanline_ >= 144) {
        fail(std::format("DX LCDC effect entry {} names non-visible scanline {}", index, lcdc_effect_scanline_));
        return;
    }
    lcdc_effect_active_ = true;
}

void NativeObjPaletteState::observe_lcdc_effect_end() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kLcdcEffectBank) return;
    lcdc_effect_active_        = false;
    normal_raster_copy_active_ = false;
}

void NativeObjPaletteState::observe_normal_raster_begin() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kDxPaletteBank) return;
    if (!lcdc_effect_active_) {
        fail("DX normal OBJ raster reload has no semantic LCDC scanline context");
        return;
    }
    freeze_raster_leading();
    normal_raster_copy_active_ = true;
}

void NativeObjPaletteState::record_raster_transition() {
    if (!healthy_) return;
    if (!lcdc_effect_active_) {
        fail("DX OBJ raster write has no semantic LCDC scanline context");
        return;
    }

    std::size_t destination = raster_transition_count_;
    if (destination != 0) {
        const std::uint8_t previous = raster_transition_scanlines_[destination - 1];
        if (lcdc_effect_scanline_ < previous) {
            fail(std::format("DX OBJ raster scanline {} follows later scanline {} in one frame", lcdc_effect_scanline_,
                             previous));
            return;
        }
        if (lcdc_effect_scanline_ == previous) destination -= 1;
    }
    if (destination >= kNativeObjRasterTransitionCapacity) {
        fail(std::format("DX OBJ raster timeline exceeds {} transitions in one frame",
                         kNativeObjRasterTransitionCapacity));
        return;
    }

    std::copy_n(bytes_.begin(), 6 * 8, raster_transition_bytes_[destination].begin());
    raster_transition_known_masks_[destination] = known_.to_ullong() & ((std::uint64_t{1} << (6 * 8)) - 1);
    raster_transition_scanlines_[destination]   = lcdc_effect_scanline_;
    if (destination == raster_transition_count_) ++raster_transition_count_;
    raster_epoch_ = vblank_epoch_;
    ++revision_;
}

void NativeObjPaletteState::observe_normal_raster_end() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kDxPaletteBank) return;
    if (!normal_raster_copy_active_) {
        fail("DX normal OBJ raster reload completed without a matching semantic begin");
        return;
    }
    normal_raster_copy_active_ = false;
    record_raster_transition();
}

void NativeObjPaletteState::observe_raster() {
    if (!healthy_ || !machine_ || machine_->rom_bank() != kDxPaletteBank) return;
    const std::uint8_t source_low = machine_->registers().a();
    if (source_low != 0x70 && source_low != 0x78 && source_low != 0x80) {
        fail(std::format("DX raster palette reached $17:$7a60 with source low ${:02x}", source_low));
        return;
    }
    if (!lcdc_effect_active_) {
        fail("DX OBJ raster writer was invoked outside the semantic LCDC effect dispatcher");
        return;
    }
    freeze_raster_leading();

    const std::uint16_t source = static_cast<std::uint16_t>(0x7A00 | source_low);
    for (std::size_t palette = 0; palette < 6; ++palette) {
        if (!apply_rom_copy(source, palette * 8, 8)) return;
    }
    record_raster_transition();
}

bool NativeObjPaletteState::resolve(std::span<const std::uint8_t> wram, NativeObjPalette& out,
                                    std::string& error) const {
    error.clear();
    if (!bound_) {
        error = "native OBJ palette observer is not bound";
        return false;
    }
    if (!dx_colours_) return build_native_obj_palette(image_, wram, false, out, error);
    if (!healthy_) {
        error = last_error_;
        return false;
    }
    if (!known_.all()) {
        error = std::format("native DX OBJ palette knows {} of 64 bytes; restore a matching native checkpoint or "
                            "reach a complete semantic loader call",
                            known_.count());
        return false;
    }

    NativeObjPalette built;
    convert_dx(bytes_, built.rgb);
    built.provenance           = provenance_;
    built.covered_palette_mask = 0xFF;
    if (wram.size() > kObjectSelectorOffset) {
        built.object_selector     = wram[kObjectSelectorOffset];
        built.palette5_overridden = wram[kBackgroundStateOffset] == 0 || wram[kPalette5FlagsOffset] != 0;
    }

    const bool raster_active = raster_transition_count_ != 0 && raster_epoch_ == vblank_epoch_;
    built.raster.active      = raster_active;
    if (raster_active) {
        built.static_palette_exact    = false;
        built.raster.transition_count = raster_transition_count_;
        for (std::size_t palette = 0; palette < 6; ++palette) {
            convert_dx_palette(std::span<const std::uint8_t, 8>(raster_leading_bytes_.data() + palette * 8, 8),
                               std::span<float, 12>(built.raster.leading_rgb.data() + palette * 12, 12));
        }
        bool transitions_known                   = true;
        constexpr std::uint64_t kRasterKnownMask = (std::uint64_t{1} << (6 * 8)) - 1;
        for (std::size_t transition = 0; transition < raster_transition_count_; ++transition) {
            auto& destination          = built.raster.transitions[transition];
            destination.first_scanline = raster_transition_scanlines_[transition];
            destination.last_scanline =
                transition + 1 < raster_transition_count_
                    ? static_cast<std::uint8_t>(raster_transition_scanlines_[transition + 1] - 1)
                    : 143;
            destination.observed = true;
            for (std::size_t palette = 0; palette < 6; ++palette) {
                convert_dx_palette(
                    std::span<const std::uint8_t, 8>(raster_transition_bytes_[transition].data() + palette * 8, 8),
                    std::span<float, 12>(destination.rgb.data() + palette * 12, 12));
            }
            transitions_known = transitions_known && raster_transition_known_masks_[transition] == kRasterKnownMask;
        }
        built.raster_effects_covered = raster_leading_known_.all() && transitions_known;
    }
    out = built;
    return true;
}

NativeObjStaticPaletteStatus NativeObjPaletteState::resolve_presentable(std::span<const std::uint8_t> wram,
                                                                        NativeObjPalette& out, std::string& error) {
    NativeObjPalette candidate;
    if (!resolve(wram, candidate, error)) {
        const bool first          = !static_rejection_latched_;
        static_rejection_latched_ = true;
        if (!first) error.clear();
        return first ? NativeObjStaticPaletteStatus::kUnavailableFirst
                     : NativeObjStaticPaletteStatus::kUnavailableRepeat;
    }
    if (candidate.raster.active && !candidate.raster_effects_covered) {
        const bool first          = !static_rejection_latched_;
        static_rejection_latched_ = true;
        if (first) {
            error = std::format("DX OBJ raster timeline has {} transitions but incomplete semantic palette "
                                "provenance",
                                candidate.raster.transition_count);
        } else {
            error.clear();
        }
        return first ? NativeObjStaticPaletteStatus::kUnavailableFirst
                     : NativeObjStaticPaletteStatus::kUnavailableRepeat;
    }
    static_rejection_latched_ = false;
    out                       = candidate;
    return NativeObjStaticPaletteStatus::kReady;
}

NativeObjStaticPaletteStatus NativeObjPaletteState::resolve_static(std::span<const std::uint8_t> wram,
                                                                   NativeObjPalette& out, std::string& error) {
    NativeObjPalette candidate;
    if (!resolve(wram, candidate, error)) {
        const bool first          = !static_rejection_latched_;
        static_rejection_latched_ = true;
        if (!first) error.clear();
        return first ? NativeObjStaticPaletteStatus::kUnavailableFirst
                     : NativeObjStaticPaletteStatus::kUnavailableRepeat;
    }
    if (!candidate.static_palette_exact) {
        const bool first          = !static_rejection_latched_;
        static_rejection_latched_ = true;
        if (first) {
            error = "DX OBJ raster presentation is active: the static renderer needs original 160x144 guest "
                    "scanline Y per actor fragment plus the captured palette timeline; one uniform palette "
                    "cannot represent it";
        } else {
            error.clear();
        }
        return first ? NativeObjStaticPaletteStatus::kRasterUnsupportedFirst
                     : NativeObjStaticPaletteStatus::kRasterUnsupportedRepeat;
    }
    static_rejection_latched_ = false;
    out                       = candidate;
    return NativeObjStaticPaletteStatus::kReady;
}

} // namespace ffa::app
