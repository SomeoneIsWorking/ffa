#pragma once

#include <vector>

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

// The two live palettes used by terrain and sprites. `cgb_hardware` stays true when the UI asks to
// display DMG shades, because tile attributes and the second VRAM bank still belong to the machine.
struct LivePalette {
    bool cgb_hardware = false;
    std::vector<float> background;
    std::vector<float> objects;
};

LivePalette build_live_palette(const gb::Machine& machine, bool dx_colours);

} // namespace ffa::app
