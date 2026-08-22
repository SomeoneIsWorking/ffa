// Cohesive lifecycle owner for semantic native actor presentation.
#pragma once

#include <cstdint>
#include <span>
#include <string>

#include "app/native_actors.h"
#include "app/native_obj_atlas.h"
#include "app/native_obj_palette.h"
#include "game/state.h"

namespace ffa::gb {
class Machine;
class SymbolTable;
} // namespace ffa::gb

namespace ffa::app {

struct NativeRendererDiagnostic {
    NativeActorOracle actors;
    NativeObjAtlasOracle atlas;
    NativeObjPaletteOracle palette;
    bool palette_checked   = false;
    bool mutation_detected = false;

    bool passed() const {
        return actors.passed() && atlas.passed() && (!palette_checked || palette.passed()) && mutation_detected;
    }
};

// Owns the three histories that jointly describe actor presentation. The entry point binds and
// resets them together; scene assembly receives narrow access to their native products. Persistent
// sidecar identity and guest/native load ordering belong to NativeRendererCheckpoint, not here.
class NativeRendererState {
  public:
    bool bind(gb::Machine& machine, const gb::SymbolTable& symbols, std::span<const std::uint8_t> executed_rom,
              bool dx_colours, std::string& error);
    bool reset(std::string& error);

    NativeRendererDiagnostic run_diagnostic() const;

    NativeActorState& actor_state() { return actors_; }
    const NativeActorState& actor_state() const { return actors_; }
    NativeObjAtlas& atlas() { return atlas_; }
    const NativeObjAtlas& atlas() const { return atlas_; }
    NativeObjPaletteState& palette_state() { return palette_; }
    const NativeObjPaletteState& palette_state() const { return palette_; }
    bool bound() const { return bound_; }

    // A title/pre-game snapshot contains leftover WRAM bytes but no presented player owner. Only
    // an on-screen entity in the ROM-proved player slot licenses reconstruction of gameplay caches.
    static NativeObjBootstrapScope bootstrap_scope(const game::Snapshot& snapshot);

  private:
    gb::Machine* machine_ = nullptr;
    game::StateView view_;
    NativeActorState actors_;
    NativeObjAtlas atlas_;
    NativeObjPaletteState palette_;
    bool bound_      = false;
    bool dx_colours_ = false;
};

} // namespace ffa::app
