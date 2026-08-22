#include "app/native_actors.h"

#include <cstddef>

#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::app {
namespace {

constexpr std::size_t kRomBankSize = 0x4000;
constexpr int kObjectOffset        = 0x0200; // wObjectRuntimeData - $c000
constexpr int kObjectStride        = 0x10;
constexpr int kNpcRuntimeOffset    = 0x04E0; // wNpcRuntimeData - $c000
constexpr int kNpcRuntimeStride    = 0x18;
constexpr int kNpcRuntimeCount     = 8;
constexpr int kDxSelectorOffset    = 0x1C01; // WRAM bank 1, $dc01
constexpr int kDxColourBank        = 0x14;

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
                std::uint8_t dmg_obp1, std::uint8_t& palette) {
    if (image.size() < 0x15 * kRomBankSize || wram.size() <= kDxSelectorOffset) return false;
    const std::uint8_t selector = wram[kDxSelectorOffset];
    const std::uint8_t shifted  = static_cast<std::uint8_t>((selector >> 1) | (selector & 0x80)); // SM83 SRA
    const std::uint8_t page     = static_cast<std::uint8_t>(shifted + 0x41);
    const std::uint8_t index    = static_cast<std::uint8_t>(tile + ((selector & 1) ? 0x80 : 0));
    const std::uint16_t address = static_cast<std::uint16_t>(page << 8 | index);
    if (!rom_byte(image, kDxColourBank, address, palette) || palette >= 8) return false;
    if (dmg_obp1 == 0xBF && palette >= 2 && palette < 5) palette = 7;
    return true;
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
    machine_    = &machine;
    rom_        = executed_rom;
    dx_colours_ = dx_colours;
    machine.watch_execute(*address, [this] { observe_call(); });
    bound_ = true;
    lucent::info("render", "native actor boundary: setMetaspriteForObject at ${:04x}; OAM is not observed", *address);
    return true;
}

bool NativeActorState::latch(int slot, std::uint16_t metasprite, int bank, int entry, bool observed) {
    if (slot < 0 || slot >= game::kEntitySlots || bank < 0 || entry < 0 || entry > 0xFF) return false;
    const std::uint16_t address = static_cast<std::uint16_t>(metasprite + entry * 3);
    Selection selection;
    if (!rom_byte(rom_, bank, address, selection.attr) ||
        !rom_byte(rom_, bank, static_cast<std::uint16_t>(address + 1), selection.tile_left) ||
        !rom_byte(rom_, bank, static_cast<std::uint16_t>(address + 2), selection.tile_right))
        return false;
    selection.metasprite       = metasprite;
    selection.bank             = static_cast<std::uint8_t>(bank);
    selection.entry            = static_cast<std::uint8_t>(entry);
    selection.valid            = true;
    selection.observed         = observed;
    previous_selections_[slot] = selections_[slot];
    selections_[slot]          = selection;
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
    if (!latch(slot, metasprite, bank, registers.de / 3, true)) {
        lucent::error("render", "native actor call could not read table {:02x}:{:04x} entry {}", bank, metasprite,
                      registers.de / 3);
    }
}

void NativeActorState::seed(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram) {
    if (!bound_) return;
    selections_.fill({});
    previous_selections_.fill({});
    for (const game::Entity& entity : snapshot.entities) {
        if (!entity.onscreen()) continue;
        const int bank = table_bank(entity);
        const int row  = seed_row(entity, snapshot, wram, rom_);
        if (bank < 0 || row < 0 ||
            !latch(entity.slot, entity.metasprite, bank, row * 4 + direction_index(entity.raw_facing), false)) {
            lucent::error("render", "could not seed native actor slot {} meta ${:04x}", entity.slot, entity.metasprite);
        }
    }
}

NativeActorResult NativeActorState::resolve(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                                            std::uint8_t dmg_obp1) {
    NativeActorResult result;
    for (const game::Entity& entity : snapshot.entities) {
        if (!entity.onscreen()) continue;
        ++result.requested;
        Selection& selection = selections_[entity.slot];
        if (!selection.valid || selection.metasprite != entity.metasprite) {
            const int bank = table_bank(entity);
            const int row  = seed_row(entity, snapshot, wram, rom_);
            if (bank >= 0 && row >= 0)
                latch(entity.slot, entity.metasprite, bank, row * 4 + direction_index(entity.raw_facing), false);
        }
        if (!selection.valid || selection.metasprite != entity.metasprite) {
            ++result.unresolved;
            lucent::error("render", "native actor slot {} has no semantic metasprite selection", entity.slot);
            continue;
        }

        std::uint8_t final_attr = static_cast<std::uint8_t>(selection.attr & 0xE8);
        if (dx_colours_) {
            std::uint8_t palette = 0;
            if (!dx_palette(rom_, wram, selection.tile_left, dmg_obp1, palette)) {
                ++result.unresolved;
                lucent::error("render", "DX palette lookup did not resolve actor slot {} tile ${:02x}", entity.slot,
                              selection.tile_left);
                continue;
            }
            final_attr = static_cast<std::uint8_t>(final_attr | palette);
        } else if (selection.attr & 0x10) {
            final_attr = static_cast<std::uint8_t>(final_attr | 1);
        }

        if (selection.observed) ++result.observed;
        else ++result.seeded;
        result.actors.push_back({entity.slot, entity.x, entity.y, selection.tile_left, selection.tile_right, final_attr,
                                 entity.slot == game::kPlayerSlot, false});
    }
    lucent::debug("render", "native actor state: {} of {} resolved ({} observed calls, {} save-state seeds)",
                  result.actors.size(), result.requested, result.observed, result.seeded);
    return result;
}

NativeActorOracle NativeActorState::compare_with_oam(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                                                     std::span<const std::uint8_t> oam, std::uint8_t dmg_obp1) const {
    NativeActorOracle oracle;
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

        const auto expected_attr = [&](const Selection& candidate, std::uint8_t& attr) {
            attr = static_cast<std::uint8_t>(candidate.attr & 0xE8);
            if (dx_colours_) {
                std::uint8_t palette = 0;
                if (!dx_palette(rom_, wram, candidate.tile_left, dmg_obp1, palette)) return false;
                attr = static_cast<std::uint8_t>(attr | palette);
            } else if (candidate.attr & 0x10) {
                attr = static_cast<std::uint8_t>(attr | 1);
            }
            return true;
        };
        const auto matches = [&](const Selection& candidate, std::uint8_t attr) {
            return oam[offset + 2] == candidate.tile_left && oam[offset + 3] == attr &&
                   oam[offset + 6] == candidate.tile_right && oam[offset + 7] == attr;
        };

        std::uint8_t current_attr = 0;
        if (!expected_attr(selection, current_attr)) {
            ++oracle.missing;
            continue;
        }
        ++oracle.compared;
        if (matches(selection, current_attr)) continue;

        const Selection& previous  = previous_selections_[entity.slot];
        std::uint8_t previous_attr = 0;
        if (previous.valid && previous.observed && previous.metasprite == entity.metasprite &&
            expected_attr(previous, previous_attr) && matches(previous, previous_attr)) {
            ++oracle.one_call_lag;
            continue;
        }

        {
            ++oracle.differed;
            lucent::error("render",
                          "native actor slot {} differs: native ${:02x}/${:02x} attr ${:02x}, "
                          "oracle ${:02x}/${:02x} attr ${:02x}/${:02x}",
                          entity.slot, selection.tile_left, selection.tile_right, current_attr, oam[offset + 2],
                          oam[offset + 6], oam[offset + 3], oam[offset + 7]);
        }
    }
    lucent::info("render",
                 "native actor oracle: {} requested, {} observed and compared, {} at the newest "
                 "call, {} one-call hardware lag, {} seed(s), {} missing, {} DIFFERED — {}",
                 oracle.requested, oracle.compared, oracle.compared - oracle.one_call_lag, oracle.one_call_lag,
                 oracle.seeded, oracle.missing, oracle.differed, oracle.passed() ? "PASS" : "FAIL");
    return oracle;
}

} // namespace ffa::app
