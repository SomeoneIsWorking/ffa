#include "probe/autopilot.h"

#include "lucent/log.h"

namespace ffa::probe {

bool Autopilot::bind(const gb::SymbolTable& symbols, std::string& error) {
    const auto dialog     = symbols.address_of("wDialogType");
    const auto length     = symbols.address_of("wNameEntryNameLength");
    const auto main_state = symbols.address_of("wMainGameState");
    if (!dialog || !length || !main_state) {
        error = "autopilot needs wDialogType, wNameEntryNameLength and wMainGameState in rom.sym";
        return false;
    }
    dialog_type_     = *dialog;
    name_length_     = *length;
    main_state_      = *main_state;
    phase_           = Phase::kOpening;
    pulse_frame_     = 0;
    names_completed_ = 0;
    name_confirmed_  = false;
    bound_           = true;
    return true;
}

void Autopilot::apply(gb::Machine& machine, int frame) {
    if (!bound_) return;

    // Keep the original source-timed title/new-game presses.  They are authored presentation
    // timing, while the transition that previously stalled is selected from live menu state below.
    if (frame == 240) machine.set_button(gb::Button::kStart, true);
    if (frame == 250) machine.set_button(gb::Button::kStart, false);
    if (frame == 320) machine.set_button(gb::Button::kA, true);
    if (frame == 330) machine.set_button(gb::Button::kA, false);

    switch (phase_) {
    case Phase::kOpening:
        if (machine.peek(dialog_type_) != 0x1e) return;
        // A blank name cannot be confirmed by START (the source returns immediately), so type
        // the first cell in the source's name table.  The exact glyph is irrelevant to this
        // probe; selecting it exercises the real add-letter path.
        if (machine.peek(name_length_) == 0) {
            machine.set_button(gb::Button::kA, (pulse_frame_++ % 12) < 4);
            phase_ = Phase::kReleaseLetter;
            lucent::info("gb", "autopilot: name-entry state reached; selecting the first name cell");
        } else {
            machine.set_button(gb::Button::kStart, true);
            phase_ = Phase::kReleaseConfirm;
        }
        return;
    case Phase::kReleaseLetter:
        // Menu input has its own repeat/debounce cadence. Keep the source A button held until
        // the ROM reports that the letter was accepted; releasing after one frame can land
        // between input polls and leaves the name blank forever.
        if (machine.peek(name_length_) == 0) {
            machine.set_button(gb::Button::kA, (pulse_frame_++ % 12) < 4);
            return;
        }
        machine.set_button(gb::Button::kA, false);
        machine.set_button(gb::Button::kStart, true);
        pulse_frame_ = 1;
        phase_       = Phase::kReleaseConfirm;
        lucent::info("gb", "autopilot: name entered; confirming through the source START path");
        return;
    case Phase::kReleaseConfirm:
        if (machine.peek(dialog_type_) == 0x1e) {
            machine.set_button(gb::Button::kStart, (pulse_frame_++ % 12) < 4);
            return;
        }
        machine.set_button(gb::Button::kStart, false);
        if (machine.peek(main_state_) == 0x0f) {
            ++names_completed_;
            pulse_frame_ = 0;
            phase_       = Phase::kOpening;
            lucent::info("gb", "autopilot: name-entry page {} accepted; waiting for the next source page",
                         names_completed_);
            return;
        }
        phase_          = Phase::kComplete;
        name_confirmed_ = true;
        lucent::info("gb", "autopilot: name-entry dismissed by the source menu state");
        return;
    case Phase::kComplete: return;
    }
}

} // namespace ffa::probe
