// Native actor-presentation state reconstructed at the game's semantic metasprite boundary.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <vector>

#include "game/state.h"
#include "world/diorama_mesh.h"

namespace ffa::gb {
class Machine;
class SymbolTable;
} // namespace ffa::gb

namespace ffa::app {

struct NativeActorResult {
    std::vector<world::ActorSprite> actors;
    int requested  = 0;
    int unresolved = 0;
    int observed   = 0;
    int seeded     = 0;
};

struct NativeActorOracle {
    int requested    = 0;
    int compared     = 0;
    int seeded       = 0;
    int missing      = 0;
    int differed     = 0;
    int one_call_lag = 0;

    bool passed() const {
        return requested > 0 && compared == requested && seeded == 0 && missing == 0 && differed == 0;
    }
};

// setMetaspriteForObject is the one semantic boundary shared by the player, followers, NPCs,
// bosses, projectiles, attacks, and effects. Its inputs are an object pointer and a ROM-table
// offset: exactly the information a native renderer needs, before the guest converts it into
// shadow OAM. This class latches that selection and later combines it with the object's semantic
// WRAM position. Neither capture nor resolve reads hardware OAM or the shadow-OAM buffers.
class NativeActorState {
  public:
    bool bind(gb::Machine& machine, const gb::SymbolTable& symbols, std::span<const std::uint8_t> executed_rom,
              bool dx_colours, std::string& error);

    // A save state may already be between metasprite calls when the tracker is installed. Seed
    // those actors by porting the frame-selection rules. The next real semantic call replaces a
    // seed with an observed selection; seeds are counted so a headless gate cannot mistake them
    // for observed provenance.
    void seed(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram);

    NativeActorResult resolve(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                              std::uint8_t dmg_obp1);

    // Headless differential oracle only. Hardware OAM is read here to falsify the native latch,
    // never to build geometry or fill missing state.
    NativeActorOracle compare_with_oam(const game::Snapshot& snapshot, std::span<const std::uint8_t> wram,
                                       std::span<const std::uint8_t> oam, std::uint8_t dmg_obp1) const;

    std::uint64_t calls() const { return calls_; }

  private:
    struct Selection {
        std::uint16_t metasprite = 0;
        std::uint8_t tile_left   = 0;
        std::uint8_t tile_right  = 0;
        std::uint8_t attr        = 0;
        std::uint8_t bank        = 0;
        std::uint8_t entry       = 0;
        bool valid               = false;
        bool observed            = false;
    };

    bool latch(int slot, std::uint16_t metasprite, int bank, int entry, bool observed);
    void observe_call();

    gb::Machine* machine_ = nullptr;
    std::span<const std::uint8_t> rom_;
    std::array<Selection, game::kEntitySlots> selections_{};
    std::array<Selection, game::kEntitySlots> previous_selections_{};
    bool dx_colours_     = false;
    bool bound_          = false;
    std::uint64_t calls_ = 0;
};

} // namespace ffa::app
