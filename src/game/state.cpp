#include "game/state.h"

#include <format>

#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::game {
namespace {

// Entity struct offsets, from the disassembly's own annotation of wObjectRuntimeData.
constexpr int kOffFacing     = 0x00;
constexpr int kOffSpeed      = 0x01;
constexpr int kOffCollision  = 0x02;
constexpr int kOffY          = 0x04;
constexpr int kOffX          = 0x05;
constexpr int kOffMetasprite = 0x06;
// 08-09: "Shadow OAM memory location" in the disassembly's own annotation of wObjectRuntimeData.
// initObjects (bank00:$0bd1) writes wOAMBuffer + 16*i here for every one of the twenty slots.
constexpr int kOffShadowOam = 0x08;
// Eight bytes of shadow OAM per object, which is what initObjects' DE actually steps by: the loop
// ends with `pop DE` restoring DE + 8, so slot i is handed wOAMBuffer + 8*i.
constexpr int kShadowOamStride = 8;

} // namespace

const char* Entity::facing_name() const {
    switch (facing()) {
    case kEast: return "east";
    case kWest: return "west";
    case kNorth: return "north";
    case kSouth: return "south";
    case 0: return "none";
    default: return "mixed";
    }
}

int Snapshot::onscreen_entity_count() const {
    int n = 0;
    for (const auto& e : entities) {
        if (e.onscreen()) ++n;
    }
    return n;
}

int Snapshot::active_entity_count() const {
    int n = 0;
    for (const auto& e : entities) {
        if (e.active()) ++n;
    }
    return n;
}

bool StateView::bind(const gb::SymbolTable& symbols, std::string& error) {
    bound_ = false;
    std::vector<std::string> missing;
    int requested = 0;

    auto need = [&](std::uint16_t& dst, const char* name) {
        ++requested;
        if (const auto addr = symbols.address_of(name)) {
            dst = *addr;
        } else {
            missing.emplace_back(name);
        }
    };

    need(b_.objects, "wObjectRuntimeData");
    need(b_.room_tiles, "wRoomTiles");
    need(b_.map_number, "wMapNumber");
    need(b_.room_x, "wRoomX");
    need(b_.room_y, "wRoomY");
    need(b_.door_states, "wDoorStates");
    need(b_.scroll_direction, "wScrollDirection");
    need(b_.encoding_type, "wMapEncodingType");
    need(b_.main_state, "wMainGameState");
    need(b_.main_state_flags, "wMainGameStateFlags");
    need(b_.joypad, "wJoypadInput");
    need(b_.hp_low, "wHPLow");
    need(b_.hp_high, "wHPHigh");
    need(b_.max_hp_low, "wMaxHPLow");
    need(b_.max_hp_high, "wMaxHPHigh");
    need(b_.mana_low, "wManaLow");
    need(b_.mana_high, "wManaHigh");
    need(b_.max_mana_low, "wMaxManaLow");
    need(b_.max_mana_high, "wMaxManaHigh");
    need(b_.level, "wLevel");
    need(b_.stamina, "wStatStamina");
    need(b_.power, "wStatPower");
    need(b_.wisdom, "wStatWisdom");
    need(b_.oam_buffer, "wOAMBuffer");

    if (!missing.empty()) {
        std::string list;
        for (std::size_t i = 0; i < missing.size(); ++i) {
            if (i) list += ", ";
            list += missing[i];
        }
        error = std::format("state view cannot bind: {} of {} symbols missing from {} ({}). The symbol table is "
                            "stale or from a different build — re-run ./scripts/build-rom.sh",
                            missing.size(), requested, symbols.source().string(), list);
        return false;
    }

    bound_ = true;
    lucent::info("state", "bound {} symbols: objects ${:04x}, roomTiles ${:04x}, map ${:04x}", requested, b_.objects,
                 b_.room_tiles, b_.map_number);
    return true;
}

Snapshot StateView::sample(const gb::Machine& machine) const {
    Snapshot s;
    if (!bound_) {
        // Never hand back a zeroed snapshot that looks like a real world at the origin.
        lucent::error("state", "sample() called before bind() — returning an empty snapshot");
        return s;
    }

    // WRAM is read through the direct view: no side effects, and no per-byte call into the core.
    const std::span<const std::uint8_t> ram = machine.wram();
    const auto at                           = [&](std::uint16_t addr) -> std::uint8_t {
        const std::size_t off = static_cast<std::size_t>(addr) - 0xC000;
        return off < ram.size() ? ram[off] : 0;
    };
    const auto at16 = [&](std::uint16_t lo, std::uint16_t hi) -> std::uint16_t {
        return static_cast<std::uint16_t>(at(lo) | at(hi) << 8);
    };

    s.main_state       = at(b_.main_state);
    s.main_state_flags = at(b_.main_state_flags);
    s.joypad           = at(b_.joypad);

    s.room.map              = at(b_.map_number);
    s.room.x                = at(b_.room_x);
    s.room.y                = at(b_.room_y);
    s.room.door_states      = at(b_.door_states);
    s.room.scroll_direction = at(b_.scroll_direction);
    s.room.encoding_type    = at(b_.encoding_type);
    for (int i = 0; i < kRoomW * kRoomH; ++i) { s.room.tiles[i] = at(static_cast<std::uint16_t>(b_.room_tiles + i)); }

    s.player.hp       = at16(b_.hp_low, b_.hp_high);
    s.player.max_hp   = at16(b_.max_hp_low, b_.max_hp_high);
    s.player.mana     = at16(b_.mana_low, b_.mana_high);
    s.player.max_mana = at16(b_.max_mana_low, b_.max_mana_high);
    s.player.level    = at(b_.level);
    s.player.stamina  = at(b_.stamina);
    s.player.power    = at(b_.power);
    s.player.wisdom   = at(b_.wisdom);

    for (int i = 0; i < kEntitySlots; ++i) {
        const auto base = static_cast<std::uint16_t>(b_.objects + i * kEntityStride);
        Entity& e       = s.entities[i];
        e.slot          = i;
        e.raw_facing    = at(static_cast<std::uint16_t>(base + kOffFacing));
        e.speed         = at(static_cast<std::uint16_t>(base + kOffSpeed));
        e.collision     = at(static_cast<std::uint16_t>(base + kOffCollision));
        e.y             = at(static_cast<std::uint16_t>(base + kOffY));
        e.x             = at(static_cast<std::uint16_t>(base + kOffX));
        e.metasprite    = static_cast<std::uint16_t>(at(static_cast<std::uint16_t>(base + kOffMetasprite)) |
                                                     at(static_cast<std::uint16_t>(base + kOffMetasprite + 1)) << 8);
        // initObjects (bank00:$0bd1) assigns slot i the shadow-OAM pointer wOAMBuffer + 8*i and
        // nothing else writes it, so a slot carrying any other pointer is one the guest has not
        // initialised. The stride is 8, not the 16-byte record size: each object's shadow OAM is
        // eight bytes, which destroyObject ($0b0e) zero-fills with B = 8. See Entity::active() for
        // why this has to be a separate question from the facing byte.
        e.guest_written = at16(static_cast<std::uint16_t>(base + kOffShadowOam),
                               static_cast<std::uint16_t>(base + kOffShadowOam + 1)) ==
                          static_cast<std::uint16_t>(b_.oam_buffer + i * kShadowOamStride);
    }
    return s;
}

} // namespace ffa::game
