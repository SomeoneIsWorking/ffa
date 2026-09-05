#pragma once

#include <cstdint>
#include <string>

#include "gb/machine.h"
#include "gb/symbols.h"

namespace ffa::probe {

// Drives only the deterministic opening path used by headless diagnostics.  The title and menu
// timings remain source-driven; the name-entry transition is selected from the ROM's own state
// symbols rather than from a frame number.
class Autopilot {
  public:
    bool bind(const gb::SymbolTable& symbols, std::string& error);
    void apply(gb::Machine& machine, int frame);

    bool name_confirmed() const { return name_confirmed_; }

  private:
    enum class Phase : std::uint8_t {
        kOpening,
        kReleaseLetter,
        kReleaseConfirm,
        kComplete,
    };

    std::uint16_t dialog_type_ = 0;
    std::uint16_t name_length_ = 0;
    std::uint16_t main_state_  = 0;
    Phase phase_               = Phase::kOpening;
    int pulse_frame_           = 0;
    int names_completed_       = 0;
    bool bound_                = false;
    bool name_confirmed_       = false;
};

} // namespace ffa::probe
