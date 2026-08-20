#pragma once

#include <cstdint>
#include <vector>

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

// BG and OBJ tile pixels decoded as colour indices. Palette selection remains in the mesh, so one
// atlas supports the live DX colours and the UI's DMG-colour view without rebuilding geometry.
struct LiveTileAtlases {
    std::vector<std::uint8_t> background;
    std::vector<std::uint8_t> objects;
};

LiveTileAtlases build_live_tile_atlases(const gb::Machine& machine);

} // namespace ffa::app
