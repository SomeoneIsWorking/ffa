#include "world/outdoor_terrain.h"

namespace ffa::world {

TerrainClass classify_metatile(int map, std::uint8_t metatile) {
    if (map == 0x00 || map == 0x01) {
        switch (metatile) {
#define FFA_OUTDOOR_METATILE(value, terrain_class)                                                                     \
    case value: return TerrainClass::terrain_class;
#include "world/outdoor_metatile_classes.def"
#undef FFA_OUTDOOR_METATILE
        default: return TerrainClass::kUnknown;
        }
    }

    if (map == 0x0e || map == 0x0f) {
        switch (metatile) {
        case 0x1c:
        case 0x37:
        case 0x47: return TerrainClass::kTree;
        case 0x35:
        case 0x36: return TerrainClass::kBush;
        default: break;
        }
    }

    return TerrainClass::kUnknown;
}

bool terrain_is_cliff_face(TerrainClass terrain) {
    return terrain == TerrainClass::kVine || terrain == TerrainClass::kCliffWall ||
           terrain == TerrainClass::kCliffCornerW || terrain == TerrainClass::kCliffCornerE;
}

bool is_explicit_slope_metatile(int map, std::uint8_t metatile) {
    if (map != 0x00 && map != 0x01) return false;
    switch (metatile) {
#define FFA_OUTDOOR_SLOPE_METATILE(value)                                                                              \
    case value: return true;
#include "world/outdoor_slope_metatiles.def"
#undef FFA_OUTDOOR_SLOPE_METATILE
    default: return false;
    }
}

} // namespace ffa::world
