#include "app/native_actors.h"

#include <algorithm>
#include <cstddef>
#include <format>

#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::app {
namespace {

constexpr std::size_t kRomBankSize            = 0x4000;
constexpr int kObjectOffset                   = 0x0200; // wObjectRuntimeData - $c000
constexpr int kObjectStride                   = 0x10;
constexpr int kNpcRuntimeOffset               = 0x04E0; // wNpcRuntimeData - $c000
constexpr int kNpcRuntimeStride               = 0x18;
constexpr int kNpcRuntimeCount                = 8;
constexpr int kDxSelectorOffset               = 0x1C01; // WRAM bank 1, $dc01
constexpr int kDxPaletteFlagsOffset           = 0x17D0; // WRAM bank 1, $d7d0
constexpr int kDxColourBank                   = 0x14;
constexpr std::uint16_t kMetaspriteFinalStore = 0x08A9;
constexpr std::uint16_t kVblankPresentation   = 0x0074;

std::uint8_t at(std::span<const std::uint8_t> bytes, std::size_t offset) {
    return offset < bytes.size() ? bytes[offset] : 0;
}

bool rom_byte(std::span<const std::uint8_t> rom, int bank, std::uint16_t address, std::uint8_t& value) {
    if (bank < 0 || address >= 0x8000) return false;
    if (address < 0x4000) bank = 0;
    const std::size_t offset =
        static_cast<std::size_t>(bank) * kRomBankSize + (address < 0x4000 ? address : address - 0x4000);
    if (offset >= rom.size()) return false;
    value = rom[offset];
    return true;
}

int direction_index(std::uint8_t raw) {
    std::uint8_t direction = static_cast<std::uint8_t>(raw & 0x0F);
    if (raw & 0x20) {
        if (direction == game::kEast) direction = game::kWest;
        else if (direction == game::kWest) direction = game::kEast;
        else if (direction == game::kNorth) direction = game::kSouth;
        else if (direction == game::kSouth) direction = game::kNorth;
    }
    if (direction & game::kEast) return 0;
    if (direction & game::kWest) return 1;
    if (direction & game::kNorth) return 2;
    return 3;
}

bool step_phase(const game::Entity& entity, std::uint8_t main_flags) {
    if (main_flags & 0x01) return false;
    const std::uint8_t sum = static_cast<std::uint8_t>(entity.x + entity.y);
    return (((static_cast<std::uint8_t>(sum * 2) ^ sum) & 0x04) != 0);
}

int table_bank(const game::Entity& entity) {
    if (entity.metasprite < 0x4000) return 0;
    switch (entity.collision & 0xF0) {
    case 0xC0: return 0x01;
    case 0x10:
    case 0x80:
    case 0x90:
    case 0xA0:
    case 0xB0:
    case 0xD0: return 0x03;
    case 0x20: return 0x04;
    case 0x60:
    case 0x70: return 0x09;
    case 0x30:
    case 0x40:
    case 0x50: return 0x01;
    default: return -1;
    }
}

int npc_row(const game::Entity& entity, std::span<const std::uint8_t> wram, std::span<const std::uint8_t> rom,
            std::uint8_t main_flags) {
    for (int index = 0; index < kNpcRuntimeCount; ++index) {
        const std::size_t runtime = kNpcRuntimeOffset + static_cast<std::size_t>(index) * kNpcRuntimeStride;
        if (at(wram, runtime) != entity.slot) continue;
        const std::uint16_t record =
            static_cast<std::uint16_t>(at(wram, runtime + 0x12) | at(wram, runtime + 0x13) << 8);
        const std::uint8_t melee  = at(wram, runtime + 0x03);
        const std::uint8_t action = at(wram, runtime + 0x04);
        int animation_class       = 0;
        if (melee != 0xFF) animation_class = melee;
        else if ((action & 0xE0) == 0x60) animation_class = 2;
        else if (action == 2) animation_class = 4;
        else animation_class = step_phase(entity, main_flags) ? 1 : 0;

        std::uint8_t row = 0;
        if (rom_byte(rom, 0x03, static_cast<std::uint16_t>(record + 0x0A + animation_class), row)) return row;
        return -1;
    }
    return -1;
}

int seed_row(const game::Entity& entity, const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
             std::span<const std::uint8_t> rom) {
    if (entity.slot == game::kPlayerSlot) return step_phase(entity, snapshot.main_state_flags) ? 1 : 0;
    const std::uint8_t collision_class = entity.collision & 0xF0;
    if (collision_class == 0x10 || collision_class == 0x80 || collision_class == 0x90 || collision_class == 0xA0 ||
        collision_class == 0xB0 || collision_class == 0xD0)
        return npc_row(entity, wram, rom, snapshot.main_state_flags);
    return 0;
}

bool dx_palette(std::span<const std::uint8_t> image, std::span<const std::uint8_t> wram, std::uint8_t tile,
                std::uint8_t attr, std::uint8_t dmg_obp1, std::uint8_t& carry, std::uint8_t& palette) {
    if (image.size() < 0x15 * kRomBankSize || wram.size() <= kDxSelectorOffset || wram.size() <= kDxPaletteFlagsOffset)
        return false;
    const std::uint8_t selector = wram[kDxSelectorOffset];
    const std::uint8_t shifted  = static_cast<std::uint8_t>((selector >> 1) | (selector & 0x80)); // SM83 SRA
    const std::uint8_t page     = static_cast<std::uint8_t>(shifted + 0x41);
    const std::uint8_t index    = static_cast<std::uint8_t>(tile + carry);
    carry                       = static_cast<std::uint8_t>(index & 0x80);
    const std::uint16_t address = static_cast<std::uint16_t>(page << 8 | index);
    if (!rom_byte(image, kDxColourBank, address, palette)) return false;
    if (palette == 0x7F) {
        const std::uint8_t flags = wram[kDxPaletteFlagsOffset];
        if ((index & 0x7F) >= 0x20) palette = flags == 0 ? 2 : 5;
        else if (flags == 4 || flags == 8) palette = 6;
        else if (flags == 0x20 || flags == 1) palette = 7;
        else palette = 5;
    } else if (palette >= 8) {
        return false;
    }
    if (dmg_obp1 == 0xBF && palette >= 2 && palette < 5) palette = 7;
    if (attr & 0x10) palette = 7;
    return true;
}

std::uint16_t shadow_pointer(std::span<const std::uint8_t> wram, int slot) {
    const std::size_t object = kObjectOffset + static_cast<std::size_t>(slot) * kObjectStride;
    return static_cast<std::uint16_t>(at(wram, object + 8) | at(wram, object + 9) << 8);
}

} // namespace

bool NativeActorState::bind(gb::Machine& machine, const gb::SymbolTable& symbols,
                            std::span<const std::uint8_t> executed_rom, bool dx_colours, std::string& error) {
    const auto address = symbols.address_of("setMetaspriteForObject");
    if (!address) {
        error = "native actors need setMetaspriteForObject in rom.sym";
        return false;
    }
    if (executed_rom.empty()) {
        error = "native actors were given an empty executed ROM image";
        return false;
    }
    if (executed_rom.size() <= kMetaspriteFinalStore || executed_rom[kMetaspriteFinalStore] != 0x71 ||
        executed_rom[kVblankPresentation] != 0xCD) {
        error = "executed image does not preserve the proved metasprite/VBlank presentation boundaries";
        return false;
    }
    machine_    = &machine;
    rom_        = executed_rom;
    dx_colours_ = dx_colours;
    machine.watch_execute(*address, [this] { observe_call(); });
    machine.watch_execute(kMetaspriteFinalStore, [this] { complete_call(); });
    machine.watch_execute(kVblankPresentation, [this] { present_pending(); });
    bound_ = true;
    lucent::info("render", "native actor boundary: setMetaspriteForObject at ${:04x}; OAM is not observed", *address);
    return true;
}

bool NativeActorState::decode_selection(int slot, std::uint16_t metasprite, int bank, int entry, bool observed,
                                        Selection& selection) const {
    if (slot < 0 || slot >= game::kEntitySlots || bank < 0 || entry < 0 || entry > 0xFF) return false;
    const std::uint16_t address = static_cast<std::uint16_t>(metasprite + entry * 3);
    selection                   = {};
    if (!rom_byte(rom_, bank, address, selection.attr) ||
        !rom_byte(rom_, bank, static_cast<std::uint16_t>(address + 1), selection.tile_left) ||
        !rom_byte(rom_, bank, static_cast<std::uint16_t>(address + 2), selection.tile_right))
        return false;
    // The DX-patched table reader at 00:$2de2 executes `AND $ef` before returning the
    // metasprite attribute in C. Bit 4 is then reserved for the separate semantic blank-tile
    // marker; treating the raw table bit as that marker forces palette 7 on ordinary actors.
    if (dx_colours_) selection.attr = static_cast<std::uint8_t>(selection.attr & 0xEF);
    selection.metasprite = metasprite;
    selection.bank       = static_cast<std::uint8_t>(bank);
    selection.entry      = static_cast<std::uint8_t>(entry);
    selection.valid      = true;
    selection.observed   = observed;
    return true;
}

void NativeActorState::observe_call() {
    if (!machine_) return;
    ++calls_;
    const gb::Machine::Registers registers = machine_->registers();
    if (registers.hl < 0xC200 || registers.hl >= 0xC340 || ((registers.hl - 0xC200) % kObjectStride) != 0 ||
        (registers.de % 3) != 0) {
        lucent::error("render", "setMetaspriteForObject call has invalid HL=${:04x} DE=${:04x}", registers.hl,
                      registers.de);
        return;
    }
    const int slot                           = (registers.hl - 0xC200) / kObjectStride;
    const std::span<const std::uint8_t> wram = machine_->wram();
    const std::size_t object                 = kObjectOffset + static_cast<std::size_t>(slot) * kObjectStride;
    const std::uint16_t metasprite = static_cast<std::uint16_t>(at(wram, object + 6) | at(wram, object + 7) << 8);
    const int bank                 = metasprite < 0x4000 ? 0 : machine_->rom_bank();
    inflight_slot_                 = slot;
    if (!decode_selection(slot, metasprite, bank, registers.de / 3, true, inflight_selection_)) {
        inflight_slot_ = -1;
        lucent::error("render", "native actor call could not read table {:02x}:{:04x} entry {}", bank, metasprite,
                      registers.de / 3);
    }
}

void NativeActorState::complete_call() {
    if (inflight_slot_ < 0 || !inflight_selection_.valid) return;
    pending_selections_[inflight_slot_] = inflight_selection_;
    pending_slots_.set(static_cast<std::size_t>(inflight_slot_));
    inflight_selection_ = {};
    inflight_slot_      = -1;
}

void NativeActorState::present_pending() {
    for (int slot = 0; slot < game::kEntitySlots; ++slot) {
        if (pending_slots_.test(static_cast<std::size_t>(slot))) selections_[slot] = pending_selections_[slot];
    }
    pending_slots_.reset();

    const std::span<const std::uint8_t> wram = machine_->wram();
    game::Snapshot presented;
    for (int slot = 0; slot < game::kEntitySlots; ++slot) {
        const std::size_t object = kObjectOffset + static_cast<std::size_t>(slot) * kObjectStride;
        game::Entity& entity     = presented.entities[slot];
        entity.slot              = slot;
        entity.raw_facing        = at(wram, object);
        entity.collision         = at(wram, object + 2);
        entity.y                 = at(wram, object + 4);
        entity.x                 = at(wram, object + 5);
        entity.metasprite        = selections_[slot].metasprite;
    }
    const auto attributes = resolve_attributes(presented, wram, at(wram, 0x00AC));
    for (int slot = 0; slot < game::kEntitySlots; ++slot) {
        selections_[slot].attr_left   = attributes[slot].left;
        selections_[slot].attr_right  = attributes[slot].right;
        selections_[slot].attrs_valid = attributes[slot].valid;
    }
}

void NativeActorState::seed(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram) {
    if (!bound_) return;
    selections_.fill({});
    pending_selections_.fill({});
    pending_slots_.reset();
    inflight_selection_ = {};
    inflight_slot_      = -1;
    for (const game::Entity& entity : snapshot.entities) {
        if (!entity.onscreen()) continue;
        const int bank = table_bank(entity);
        const int row  = seed_row(entity, snapshot, wram, rom_);
        Selection selection;
        if (bank < 0 || row < 0 ||
            !decode_selection(entity.slot, entity.metasprite, bank, row * 4 + direction_index(entity.raw_facing), false,
                              selection)) {
            lucent::error("render", "could not seed native actor slot {} meta ${:04x}", entity.slot, entity.metasprite);
        } else {
            selections_[entity.slot]         = selection;
            pending_selections_[entity.slot] = selection;
        }
    }
    const auto attributes = resolve_attributes(snapshot, wram, at(wram, 0x00AC));
    for (int slot = 0; slot < game::kEntitySlots; ++slot) {
        selections_[slot].attr_left   = attributes[slot].left;
        selections_[slot].attr_right  = attributes[slot].right;
        selections_[slot].attrs_valid = attributes[slot].valid;
    }
}

bool NativeActorState::validate_selection(int slot, const Selection& selection, std::string& error) const {
    if (!selection.valid) {
        if (selection != Selection{}) {
            error = std::format("native actor checkpoint slot {} has data marked invalid", slot);
            return false;
        }
        return true;
    }

    Selection decoded;
    if (!decode_selection(slot, selection.metasprite, selection.bank, selection.entry, selection.observed, decoded)) {
        error = std::format("native actor checkpoint slot {} references unreadable table {:02x}:{:04x} entry {}", slot,
                            selection.bank, selection.metasprite, selection.entry);
        return false;
    }
    if (decoded.metasprite != selection.metasprite || decoded.tile_left != selection.tile_left ||
        decoded.tile_right != selection.tile_right || decoded.attr != selection.attr ||
        decoded.bank != selection.bank || decoded.entry != selection.entry || decoded.observed != selection.observed) {
        error = std::format("native actor checkpoint slot {} disagrees with its ROM metasprite table", slot);
        return false;
    }
    if (!selection.attrs_valid) {
        if (selection.attr_left != 0 || selection.attr_right != 0) {
            error = std::format("native actor checkpoint slot {} has unresolved attributes with nonzero values", slot);
            return false;
        }
        return true;
    }

    const std::uint8_t expected_flags = static_cast<std::uint8_t>(selection.attr & 0xE8);
    if ((selection.attr_left & 0xF8) != expected_flags || (selection.attr_right & 0xF8) != expected_flags) {
        error = std::format("native actor checkpoint slot {} attributes do not preserve metasprite flags", slot);
        return false;
    }
    return true;
}

bool NativeActorState::capture_checkpoint(NativeActorCheckpoint& checkpoint, std::string& error) const {
    if (!bound_) {
        error = "native actor state is not bound";
        return false;
    }
    checkpoint.selections         = selections_;
    checkpoint.pending_selections = pending_selections_;
    checkpoint.pending_slots      = pending_slots_;
    checkpoint.inflight_selection = inflight_selection_;
    checkpoint.inflight_slot      = inflight_slot_;
    checkpoint.calls              = calls_;
    if (checkpoint.inflight_slot < 0) checkpoint.inflight_selection = {};
    return validate_checkpoint(checkpoint, error);
}

bool NativeActorState::validate_checkpoint(const NativeActorCheckpoint& checkpoint, std::string& error) const {
    if (!bound_) {
        error = "native actor state is not bound";
        return false;
    }
    for (int slot = 0; slot < game::kEntitySlots; ++slot) {
        if (!validate_selection(slot, checkpoint.selections[slot], error) ||
            !validate_selection(slot, checkpoint.pending_selections[slot], error))
            return false;
        if (checkpoint.pending_slots.test(static_cast<std::size_t>(slot)) &&
            !checkpoint.pending_selections[slot].valid) {
            error = std::format("native actor checkpoint marks slot {} pending without a selection", slot);
            return false;
        }
    }
    if (checkpoint.inflight_slot < -1 || checkpoint.inflight_slot >= game::kEntitySlots) {
        error = std::format("native actor checkpoint has invalid in-flight slot {}", checkpoint.inflight_slot);
        return false;
    }
    if (checkpoint.inflight_slot < 0) {
        if (checkpoint.inflight_selection != Selection{}) {
            error = "native actor checkpoint has an in-flight selection without a slot";
            return false;
        }
    } else if (!checkpoint.inflight_selection.valid ||
               !validate_selection(checkpoint.inflight_slot, checkpoint.inflight_selection, error)) {
        if (error.empty()) error = "native actor checkpoint in-flight selection is invalid";
        return false;
    }
    return true;
}

void NativeActorState::restore_checkpoint(const NativeActorCheckpoint& checkpoint) {
    selections_         = checkpoint.selections;
    pending_selections_ = checkpoint.pending_selections;
    pending_slots_      = checkpoint.pending_slots;
    inflight_selection_ = checkpoint.inflight_selection;
    inflight_slot_      = checkpoint.inflight_slot;
    calls_              = checkpoint.calls;
}

NativeActorResult NativeActorState::resolve(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                                            std::uint8_t dmg_obp1) {
    NativeActorResult result;
    (void)dmg_obp1;
    for (const game::Entity& entity : snapshot.entities) {
        if (!entity.onscreen()) continue;
        ++result.requested;
        Selection& selection = selections_[entity.slot];
        if (!selection.valid || selection.metasprite != entity.metasprite) {
            ++result.unresolved;
            lucent::error("render", "native actor slot {} has no semantic metasprite selection", entity.slot);
            continue;
        }

        if (!selection.attrs_valid) {
            ++result.unresolved;
            lucent::error("render", "palette lookup did not resolve actor slot {} tiles ${:02x}/${:02x}", entity.slot,
                          selection.tile_left, selection.tile_right);
            continue;
        }
        if (selection.observed) ++result.observed;
        else ++result.seeded;
        result.actors.push_back({entity.slot, entity.x, entity.y, selection.tile_left, selection.tile_right,
                                 selection.attr_left, selection.attr_right, entity.slot == game::kPlayerSlot, false});
    }
    lucent::debug("render", "native actor state: {} of {} resolved ({} observed calls, {} save-state seeds)",
                  result.actors.size(), result.requested, result.observed, result.seeded);
    return result;
}

std::array<NativeActorState::Attributes, game::kEntitySlots>
NativeActorState::resolve_attributes(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                                     std::uint8_t dmg_obp1) const {
    std::array<Attributes, game::kEntitySlots> resolved{};
    struct OrderedSlot {
        int slot;
        std::uint16_t shadow;
    };
    std::vector<OrderedSlot> ordered;
    for (const game::Entity& entity : snapshot.entities) {
        if (!entity.onscreen()) continue;
        const Selection& selection = selections_[entity.slot];
        if (!selection.valid || selection.metasprite != entity.metasprite) continue;
        if (!dx_colours_) {
            const std::uint8_t base = static_cast<std::uint8_t>(selection.attr & 0xE8);
            const std::uint8_t attr = static_cast<std::uint8_t>(base | ((selection.attr & 0x10) ? 1 : 0));
            resolved[entity.slot]   = {attr, attr, true};
            continue;
        }
        ordered.push_back({entity.slot, shadow_pointer(wram, entity.slot)});
    }
    if (!dx_colours_) return resolved;

    std::sort(ordered.begin(), ordered.end(),
              [](const OrderedSlot& lhs, const OrderedSlot& rhs) { return lhs.shadow < rhs.shadow; });
    if (wram.size() <= kDxSelectorOffset) return resolved;
    std::uint8_t carry = static_cast<std::uint8_t>((wram[kDxSelectorOffset] & 1) ? 0x80 : 0);
    for (const OrderedSlot item : ordered) {
        const Selection& selection = selections_[item.slot];
        std::uint8_t left_palette  = 0;
        std::uint8_t right_palette = 0;
        if (!dx_palette(rom_, wram, selection.tile_left, selection.attr, dmg_obp1, carry, left_palette) ||
            !dx_palette(rom_, wram, selection.tile_right, selection.attr, dmg_obp1, carry, right_palette))
            continue;
        const std::uint8_t base = static_cast<std::uint8_t>(selection.attr & 0xE8);
        resolved[item.slot]     = {static_cast<std::uint8_t>(base | left_palette),
                                   static_cast<std::uint8_t>(base | right_palette), true};
    }
    return resolved;
}

NativeActorOracle NativeActorState::compare_with_oam(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                                                     std::span<const std::uint8_t> oam, std::uint8_t dmg_obp1) const {
    NativeActorOracle oracle;
    (void)dmg_obp1;
    for (const game::Entity& entity : snapshot.entities) {
        if (!entity.onscreen()) continue;
        ++oracle.requested;
        const Selection& selection = selections_[entity.slot];
        if (!selection.valid || selection.metasprite != entity.metasprite) {
            ++oracle.missing;
            continue;
        }
        if (!selection.observed) {
            ++oracle.seeded;
            continue;
        }

        const std::size_t object   = kObjectOffset + static_cast<std::size_t>(entity.slot) * kObjectStride;
        const std::uint16_t shadow = static_cast<std::uint16_t>(at(wram, object + 8) | at(wram, object + 9) << 8);
        if (shadow < 0xC000 || shadow + 7 >= 0xC0A0) {
            ++oracle.missing;
            continue;
        }
        const std::size_t offset = shadow - 0xC000;
        if (offset + 7 >= oam.size()) {
            ++oracle.missing;
            continue;
        }

        if (!selection.attrs_valid) {
            ++oracle.missing;
            continue;
        }
        const std::uint8_t oracle_attr_left =
            dx_colours_ ? oam[offset + 3] : normalize_dmg_oam_attribute(oam[offset + 3]);
        const std::uint8_t oracle_attr_right =
            dx_colours_ ? oam[offset + 7] : normalize_dmg_oam_attribute(oam[offset + 7]);
        ++oracle.compared;
        if (oam[offset + 2] == selection.tile_left && oracle_attr_left == selection.attr_left &&
            oam[offset + 6] == selection.tile_right && oracle_attr_right == selection.attr_right)
            continue;

        ++oracle.differed;
        lucent::error("render",
                      "native actor slot {} differs: native ${:02x}/${:02x} attrs ${:02x}/${:02x}, "
                      "oracle ${:02x}/${:02x} attrs ${:02x}/${:02x}",
                      entity.slot, selection.tile_left, selection.tile_right, selection.attr_left, selection.attr_right,
                      oam[offset + 2], oam[offset + 6], oracle_attr_left, oracle_attr_right);
    }
    lucent::info("render",
                 "native actor presentation oracle: {} requested, {} observed and compared, {} seed(s), {} missing, "
                 "{} DIFFERED — {}",
                 oracle.requested, oracle.compared, oracle.seeded, oracle.missing, oracle.differed,
                 oracle.passed() ? "PASS" : "FAIL");
    return oracle;
}

} // namespace ffa::app
