// The native view of live game state.
//
// This is the seam the whole port turns on. The renderer never looks at Game Boy video memory; it
// asks this class where the player is, which room is loaded, and what the twenty entity slots hold.
// Those answers come out of guest WRAM at addresses the disassembly names, so they are semantic
// (a metatile index, a room coordinate) rather than pixels — which is exactly what a 3D diorama
// needs and what a framebuffer cannot give.
//
// Every address is resolved ONCE, in bind(), and a missing symbol is a hard failure naming the
// symbol. The alternative — looking symbols up lazily and returning 0 on a miss — produces a state
// view that reports a perfectly plausible world sitting at the origin.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <vector>

namespace ffa::gb {
class Machine;
class SymbolTable;
}  // namespace ffa::gb

namespace ffa::game {

// wObjectRuntimeData holds 20 slots of 16 bytes ($c200..$c33f). Unused slots are parked at (248,0)
// with their facing byte still set, so "in use" and "on screen" are different questions.
inline constexpr int kEntitySlots = 20;
inline constexpr int kEntityStride = 16;
// The player lives in slot 4, not slot 0. This is from the ROM, not induction: createPlayerObject
// (bank01:5090) does `ld C, $04` before destroyObject and then creates the object with collision
// byte $c9 and playerMetaspriteTable. Observation agrees — replaying a recorded session, slot 4 is
// the only slot whose X/Y tracks the d-pad, and it carries collision $c9.
inline constexpr int kPlayerSlot = 4;
inline constexpr std::uint8_t kPlayerCollisionByte = 0xC9;

// wRoomTiles is 80 bytes: a room is 10x8 metatiles, and a metatile is 16x16 pixels, so a room is
// exactly one 160x128 screen of world.
inline constexpr int kRoomW = 10;
inline constexpr int kRoomH = 8;
inline constexpr int kMetatilePx = 16;

// Facing bits from entity offset 0. Not an enum: the game can have more than one set.
enum Facing : std::uint8_t { kEast = 1, kWest = 2, kNorth = 4, kSouth = 8 };

// A room is one screen, so an entity outside these bounds is parked, not merely off-camera.
inline constexpr int kScreenW = 160;
inline constexpr int kScreenH = 144;

struct Entity {
    int slot = 0;
    std::uint8_t raw_facing = 0xFF;  // $ff means the slot is unused
    std::uint8_t speed = 0;
    std::uint8_t collision = 0;      // bit0 blocked by walls, bit2 walks on water, bit7 blocks player
    std::uint8_t y = 0;
    std::uint8_t x = 0;
    std::uint16_t metasprite = 0;

    bool active() const { return raw_facing != 0xFF; }
    // Bit 7 of the facing byte means "not aligned to the 8x8 grid", not a direction.
    std::uint8_t facing() const { return static_cast<std::uint8_t>(raw_facing & 0x0F); }
    bool grid_aligned() const { return (raw_facing & 0x80) == 0; }
    const char* facing_name() const;

    // Parked slots sit at (248,0). Screen-space bounds, since a room is exactly one screen.
    bool onscreen() const { return active() && x < kScreenW && y < kScreenH && !(x == 248 && y == 0); }
};

struct Room {
    std::uint8_t map = 0;
    std::uint8_t x = 0, y = 0;              // room coordinates within the map
    std::uint8_t door_states = 0;           // bit0 E, bit1 W, bit2 N, bit3 S; set = open
    std::uint8_t scroll_direction = 0;
    // wMapEncodingType: 0 = RLE, else template. Read LIVE rather than inferred from the
    // map table, because issue #36 is a case where the static byte did not predict the
    // branch the game took and cost a wrong implementation.
    std::uint8_t encoding_type = 0;
    std::array<std::uint8_t, kRoomW * kRoomH> tiles{};  // metatile indices

    std::uint8_t tile_at(int tx, int ty) const {
        if (tx < 0 || ty < 0 || tx >= kRoomW || ty >= kRoomH) return 0;
        return tiles[static_cast<std::size_t>(ty) * kRoomW + tx];
    }
};

struct PlayerStats {
    std::uint16_t hp = 0, max_hp = 0, mana = 0, max_mana = 0;
    std::uint8_t level = 0, stamina = 0, power = 0, wisdom = 0;
};

struct Snapshot {
    std::uint8_t main_state = 0;
    std::uint8_t main_state_flags = 0;
    std::uint8_t joypad = 0;  // wJoypadInput: the buttons the GAME believes are held
    Room room;
    PlayerStats player;
    std::array<Entity, kEntitySlots> entities{};

    const Entity& player_entity() const { return entities[kPlayerSlot]; }
    int active_entity_count() const;

    // Slots are "in use" (facing != $ff) far more often than they are on screen: unused ones sit
    // parked at (248,0). Anything reasoning about what is VISIBLE must use this, not active().
    int onscreen_entity_count() const;

    // Cheap corroboration that slot 4 really is the player in this build: the ROM creates it with
    // collision byte $c9. False means the entity layout has moved and nothing downstream should be
    // trusted.
    bool player_slot_looks_right() const {
        return entities[kPlayerSlot].collision == kPlayerCollisionByte;
    }
};

class StateView {
 public:
    // Resolves every address up front. Returns false and names the missing symbols; the caller must
    // treat that as fatal rather than sampling a view that silently reads address 0.
    bool bind(const gb::SymbolTable& symbols, std::string& error);
    bool bound() const { return bound_; }

    Snapshot sample(const gb::Machine& machine) const;

    // Addresses actually in use, for diagnostics and for the hook registry.
    struct Bindings {
        std::uint16_t objects = 0, room_tiles = 0, map_number = 0, room_x = 0, room_y = 0;
        std::uint16_t door_states = 0, scroll_direction = 0, encoding_type = 0;
        std::uint16_t main_state = 0, main_state_flags = 0, joypad = 0;
        std::uint16_t hp_low = 0, hp_high = 0, max_hp_low = 0, max_hp_high = 0;
        std::uint16_t mana_low = 0, mana_high = 0, max_mana_low = 0, max_mana_high = 0;
        std::uint16_t level = 0, stamina = 0, power = 0, wisdom = 0;
    };
    const Bindings& bindings() const { return b_; }

 private:
    Bindings b_;
    bool bound_ = false;
};

}  // namespace ffa::game
