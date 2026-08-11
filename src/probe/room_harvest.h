// Recording the world as it is played: one line per distinct room, for checking the ROM decoder.
//
// This is the source of the coverage database. `tools/coverage.py` reads what this writes back
// against the ROM's own decode, which is how claims about map extraction get their denominators —
// so the format here is text on purpose: it gets diffed, by eye and by script.
//
// Lives outside main.cpp because both the headless loop and the windowed session collect it, and
// they must collect IDENTICAL data. Two copies of this walking the BG map slightly differently
// would produce two coverage databases that disagree for no reason anybody could find.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <map>
#include <set>
#include <span>
#include <string>
#include <vector>

#include "game/state.h"
#include "gb/machine.h"

namespace ffa::probe {

namespace fs = std::filesystem;

// One line per distinct room seen: map, coords, then the 80 metatile indices. Text, because it gets
// diffed against what the ROM decoder produces.
class RoomHarvest {
 public:
    // `bgp_rgb` is the 32 BG palette colours the scene is drawn with, GBC-corrected, or empty on a
    // DMG. Recorded alongside the per-cell palette INDEX, because an index on its own says which of
    // eight palettes a cell uses and nothing at all about what colour that is — and the colour is
    // exactly what a hand-woven model has to match. Palettes are per SCENE (frontier: dx-palettes),
    // so they belong to the room that was on screen when they were read.
    void observe(const game::Snapshot& s,
                 const std::array<std::uint8_t, game::kRoomW * game::kRoomH>& palettes,
                 bool have_palettes, std::span<const float> bgp_rgb = {}) {
        const std::uint32_t key = static_cast<std::uint32_t>(s.room.map) << 16 |
                                  static_cast<std::uint32_t>(s.room.x) << 8 | s.room.y;

        // A room is only recorded once its identity AND its tiles have held still for several
        // samples. Mid-transition the room registers already name the destination while wRoomTiles
        // still holds the old grid, and a single sample there records a room that never existed —
        // measured: map $00 room (0,0) captured that way matched the ROM at 28/80 while every
        // settled room matched at 80/80.
        if (s.room.scroll_direction != 0 || key != pending_key_ || s.room.tiles != pending_tiles_) {
            pending_key_ = key;
            pending_tiles_ = s.room.tiles;
            stable_ = 0;
            return;
        }
        if (++stable_ < kStableSamples) return;
        if (!seen_.insert(key).second) return;
        std::string line = std::format("{:02x} {:02x} {:02x}", s.room.map, s.room.x, s.room.y);
        for (const auto v : s.room.tiles) line += std::format(" {:02x}", v);
        // On a CGB, also record the palette each cell is drawn with. That is the only place
        // per-metatile colour exists: the DX patch stores a palette index per 8x8 BG tile in VRAM
        // bank 1, not a colour per metatile. Written as a second block so a DMG harvest stays
        // readable and Python can tell the two apart by row length.
        // An explicit flag, not an all-zero test: palette 0 is a real palette, and a room drawn
        // entirely in it would otherwise be recorded as having no colour data at all.
        if (have_palettes) {
            line += " |";
            for (const auto v : palettes) line += std::format(" {:x}", v);
        }
        // The colours those indices resolve to, as 32 rrggbb values after the second bar. Same
        // rule as above: written only when they were really read, never as zeros standing in.
        if (bgp_rgb.size() >= 32 * 3) {
            line += " |";
            for (int i = 0; i < 32; ++i) {
                line += std::format(" {:02x}{:02x}{:02x}",
                                    static_cast<int>(bgp_rgb[i * 3 + 0] * 255.0f + 0.5f),
                                    static_cast<int>(bgp_rgb[i * 3 + 1] * 255.0f + 0.5f),
                                    static_cast<int>(bgp_rgb[i * 3 + 2] * 255.0f + 0.5f));
            }
        }
        rows_.push_back(std::move(line));
    }

    bool write(const fs::path& path, std::string& error) const {
        if (rows_.empty()) {
            error = "no rooms were observed — harvested NOTHING";
            return false;
        }
        if (path.has_parent_path()) {
            std::error_code ec;
            fs::create_directories(path.parent_path(), ec);
        }
        std::ofstream out(path);
        if (!out) {
            error = std::format("cannot write {}", path.string());
            return false;
        }
        out << "# map roomX roomY, 80 metatile indices as the GAME loaded them,\n"
               "# then (CGB only) '|' and the BG palette index each cell is drawn with,\n"
               "# then '|' and that scene's 32 BG palette colours as rrggbb (8 palettes x 4)\n";
        for (const auto& r : rows_) out << r << '\n';
        return static_cast<bool>(out);
    }

    std::size_t count() const { return rows_.size(); }

 private:
    static constexpr int kStableSamples = 4;
    std::set<std::uint32_t> seen_;
    std::vector<std::string> rows_;
    std::uint32_t pending_key_ = 0xFFFFFFFF;
    std::array<std::uint8_t, game::kRoomW * game::kRoomH> pending_tiles_{};
    int stable_ = 0;
};

// Samples the world and records the room, including the per-cell BG palette when running as a CGB.
void observe_room(const gb::Machine& machine, const game::StateView& view, RoomHarvest& harvest);

}  // namespace ffa::probe
