#include "app/native_renderer_state.h"

#include <format>
#include <vector>

#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::app {

NativeObjBootstrapScope NativeRendererState::bootstrap_scope(const game::Snapshot& snapshot) {
    return snapshot.player_slot_looks_right() && snapshot.player_entity().onscreen()
               ? NativeObjBootstrapScope::kPresentedOwners
               : NativeObjBootstrapScope::kBootOnly;
}

bool NativeRendererState::bind(gb::Machine& machine, const gb::SymbolTable& symbols,
                               std::span<const std::uint8_t> executed_rom, bool dx_colours, std::string& error) {
    if (bound_) {
        error = "native renderer state is already bound";
        return false;
    }
    if (!view_.bind(symbols, error)) {
        error = std::format("native renderer needs the semantic state view: {}", error);
        return false;
    }
    if (!actors_.bind(machine, symbols, executed_rom, dx_colours, error) ||
        !atlas_.bind(machine, symbols, executed_rom, error) || !palette_.bind(machine, executed_rom, dx_colours, error))
        return false;

    machine_    = &machine;
    bound_      = true;
    dx_colours_ = dx_colours;
    return reset(error);
}

bool NativeRendererState::reset(std::string& error) {
    if (!bound_ || !machine_) {
        error = "native renderer state must be bound before reset";
        return false;
    }
    const game::Snapshot snapshot       = view_.sample(*machine_);
    const NativeObjBootstrapScope scope = bootstrap_scope(snapshot);
    NativeObjBootstrapResult bootstrap;
    if (!atlas_.reset_and_seed_required(scope, bootstrap, error)) return false;
    if (scope == NativeObjBootstrapScope::kBootOnly) {
        palette_.reset_for_power_on();
    } else if (!palette_.reset_and_seed(machine_->wram(), error)) {
        return false;
    }
    if (scope == NativeObjBootstrapScope::kPresentedOwners) actors_.seed(snapshot, machine_->wram());
    return true;
}

NativeRendererDiagnostic NativeRendererState::run_diagnostic() const {
    NativeRendererDiagnostic diagnostic;
    if (!bound_ || !machine_) {
        lucent::error("render", "native renderer diagnostic requested before bind");
        return diagnostic;
    }

    const game::Snapshot snapshot = view_.sample(*machine_);
    diagnostic.actors = actors_.compare_with_oam(snapshot, machine_->wram(), machine_->oam(), machine_->peek(0xC0AC));
    diagnostic.atlas  = atlas_.compare_with_vram(machine_->vram());
    if (dx_colours_) {
        diagnostic.palette         = palette_.compare_with_palette_ram(machine_->obj_palettes());
        diagnostic.palette_checked = true;
    }
    lucent::info("render",
                 "native OBJ atlas oracle: {}/256 tile(s) known, {}/{} bytes compared, {} tile(s)/{} "
                 "byte(s) DIFFERED — {}",
                 diagnostic.atlas.valid_tiles, diagnostic.atlas.compared_bytes,
                 diagnostic.atlas.valid_tiles * kNativeObjTileBytes, diagnostic.atlas.differed_tiles,
                 diagnostic.atlas.differed_bytes, diagnostic.atlas.passed() ? "PASS" : "FAIL");
    if (diagnostic.palette_checked) {
        lucent::info("render", "native OBJ palette oracle: {}/64 byte(s) known, {}/64 compared, {} DIFFERED — {}",
                     diagnostic.palette.known_bytes, diagnostic.palette.compared_bytes,
                     diagnostic.palette.differed_bytes, diagnostic.palette.passed() ? "PASS" : "FAIL");
    }

    std::vector<std::uint8_t> mutated(machine_->vram().begin(), machine_->vram().end());
    for (int tile = 0; tile < 256; ++tile) {
        if (!atlas_.tile(0, static_cast<std::uint8_t>(tile)).valid) continue;
        const std::size_t offset = static_cast<std::size_t>(tile) * kNativeObjTileBytes;
        if (offset >= mutated.size()) break;
        mutated[offset] ^= 1;
        const NativeObjAtlasOracle negative = atlas_.compare_with_vram(mutated);
        diagnostic.mutation_detected =
            !negative.passed() && negative.differed_tiles == 1 && negative.differed_bytes == 1;
        break;
    }
    lucent::info("render", "native OBJ atlas mutation control: {}",
                 diagnostic.mutation_detected ? "PASS (one changed byte was rejected)" : "FAIL");
    return diagnostic;
}

} // namespace ffa::app
