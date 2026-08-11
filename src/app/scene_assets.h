// Everything the diorama needs loaded before it can draw a frame, found and loaded once.
//
// WHY THIS IS A TYPE AND NOT FOUR LOCALS. main.cpp built this set twice — once in the headless
// --diorama path and once in the live window path — as two verbatim copies of the same dozen
// lines. Two copies of a load sequence is two places to add the next asset kind to, and only the
// path someone happens to run tells you when one was missed.
//
// WHY THE SEARCH WALKS UP FROM TWO ROOTS. The shape table and the assets beside it are repo DATA —
// hand-authored, not generated, and not game content — so they travel with the source. But the
// binary can be run from anywhere, so the search walks up from the working directory AND from the
// executable. Every candidate is reported with its outcome, because a diorama that silently found
// no table renders a flat default and reads as a bug in the geometry rather than a missing file.
#pragma once

#include <filesystem>
#include <string>

#include "world/art_assets.h"
#include "world/metatile_shapes.h"
#include "world/rom_data.h"
#include "world/vox_model.h"

namespace ffa::app {

struct SceneAssets {
    world::RomData rom;         // map headers + metatile attributes, from the BASE image
    world::ShapeTable shapes;   // the hand-authored placement table
    world::ArtAtlas art;        // hand-drawn replacement art named by `art=`
    world::VoxLibrary models;   // hand-woven .vox models named by `model=`

    std::filesystem::path art_dir;
    std::filesystem::path model_dir;

    // `rom_image` must be the BASE ROM, not the DX image: the DX patch edits the metatile tables,
    // so collision and terrain read from the patched image would be the wrong bytes.
    //
    // Returns false ONLY when the ROM will not load, which is the one failure that makes a diorama
    // impossible. A missing shape table or an unresolvable asset name is reported loudly and left
    // to the fallbacks that invent nothing — the room still draws, flat, and says it is unauthored.
    bool load(std::span<const std::uint8_t> rom_image, const std::filesystem::path& exe,
              std::string& error);
};

// Exposed because the shape table's own location decides where its assets live, and the harvest
// and tuning paths need the table without the rest.
bool find_shape_table(const std::filesystem::path& exe, world::ShapeTable& out);

}  // namespace ffa::app
