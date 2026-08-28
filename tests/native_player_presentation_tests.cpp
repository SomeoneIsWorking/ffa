#include "app/native_player_presentation.h"

#include <cstdint>
#include <iostream>
#include <string>
#include <string_view>
#include <vector>

namespace {

int checks   = 0;
int failures = 0;

void check(bool condition, std::string_view message) {
    ++checks;
    if (condition) return;
    ++failures;
    std::cerr << "FAIL: " << message << '\n';
}

std::vector<std::uint8_t> fixture() {
    std::vector<std::uint8_t> rom(0x22700);
    // South metasprite: slots 0 and 2, no flip.
    rom[0x4752 + 3 * 3]     = 0;
    rom[0x4752 + 3 * 3 + 1] = 0;
    rom[0x4752 + 3 * 3 + 2] = 2;
    // South standing order at $0c and stepping order at $1c.
    for (int index = 0; index < 4; ++index) {
        rom[0x475e + 0x0c + index] = static_cast<std::uint8_t>(index);
        rom[0x475e + 0x1c + index] = static_cast<std::uint8_t>(index + 4);
    }
    // Tile zero has one colour-index-1 pixel; stepping tile four has colour-index 2 instead.
    constexpr std::size_t graphics = 8 * 0x4000 + (0x5a40 - 0x4000);
    rom[graphics]                  = 0x80;
    rom[graphics + 4 * 16 + 1]     = 0x80;
    return rom;
}

} // namespace

int main() {
    ffa::app::NativePlayerPresentation presentation;
    std::string error;
    check(!ffa::app::NativePlayerPresentation::create({}, presentation, error),
          "rejects a ROM that cannot contain the proved player tables");

    std::vector<std::uint8_t> rom = fixture();
    check(ffa::app::NativePlayerPresentation::create(rom, presentation, error),
          "accepts a complete hash-validated-image-shaped fixture");
    const ffa::game::NativePlayerState standing{
        .position = {.x = 4.0f, .y = 3.0f, .z = 4.0f},
        .facing   = ffa::game::NativeFacing::kSouth,
        .walking  = false,
    };
    const auto first = presentation.build(standing, error);
    check(first && first->player_found && first->player_x == 4.0f && first->player_y == 3.0f && first->player_z == 4.0f,
          "anchors the FFA billboard at the native session's exact 3D feet position");
    check(first && first->actors_resolved == 1 && first->quads == 4 && first->referenced_tiles.test(0) &&
              first->referenced_tiles.test(3),
          "builds one semantic two-piece FFA actor without OAM grouping");
    check(presentation.atlas()[0] == 1, "decodes the standing ROM tile into the native index atlas");
    const std::uint64_t standing_revision = presentation.revision();
    check(presentation.build(standing, error).has_value() && presentation.revision() == standing_revision,
          "does not re-upload an unchanged FFA pose");

    ffa::game::NativePlayerState stepping = standing;
    stepping.walking                      = true;
    stepping.position.x += 2.0f / 16.0f;
    check(presentation.build(stepping, error).has_value() && presentation.revision() > standing_revision &&
              presentation.atlas()[0] == 2,
          "uses FFA's coordinate-derived step phase and changes to the proved walking tile order");

    std::cout << "native_player_presentation_tests: " << checks << " checks, " << failures << " failed\n";
    return failures == 0 ? 0 : 1;
}
