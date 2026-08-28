// Everything the diorama needs loaded before it can draw a frame, found and loaded once.
//
// WHY THIS IS A TYPE AND NOT FOUR LOCALS. main.cpp built this set twice — once in the headless
// --diorama path and once in the live window path — as two verbatim copies of the same dozen
// lines. Two copies of a load sequence is two places to add the next asset kind to, and only the
// path someone happens to run tells you when one was missed.
//
// WHY THE SEARCH WALKS UP FROM TWO ROOTS. Room scenes and models are repo data. Authored repo assets
// contain no game content. Reference-remake geometry stays offline; the only authored metric input
// is one validated height per global FFA plateau component. The decoded Game Boy tilemap still owns
// every component boundary, upper/lower relation, and source-art surface.
// The
// binary can be run from anywhere, so the search walks up from the working directory AND from the
// executable. Every candidate is reported with its outcome, because a diorama that silently found
// no table renders a default fallback and reads as a bug in the geometry rather than a missing file.
#pragma once

#include <filesystem>
#include <string>
#include <vector>

#include "world/cliff_embedding.h"
#include "world/rom_data.h"
#include "world/room_scenes.h"
#include "world/vox_model.h"

namespace ffa::app {

struct SceneAssets {
    world::RomData rom;                  // map headers + metatile attributes, from the BASE image
    world::CliffEmbeddingLibrary cliffs; // map-global plateau order and continuous cliff surfaces
    world::RoomSceneLibrary rooms;       // exact per-room object/landmark placements
    world::VoxLibrary models;            // hand-woven .vox models named by `model=`
    std::filesystem::path asset_root;    // repository-authored data/diorama root

    std::filesystem::path model_dir;

    // `rom_image` must be the BASE ROM, not the DX image: the DX patch edits the metatile tables,
    // so collision and terrain read from the patched image would be the wrong bytes.
    //
    // A missing room scene or an unresolvable authored asset is reported loudly and left to
    // fallbacks that invent nothing.
    // Native authored-world consumers pass false so FFA-derived plateau inference is not even
    // loaded; the embedded enhanced renderer keeps the default true path.
    bool load(std::span<const std::uint8_t> rom_image, const std::filesystem::path& exe, std::string& error,
              bool load_inferred_geometry = true);

    // One authoritative set for initial loading and live reload. Keeping these paths on separate
    // name lists caused the first live frame to discard every pattern-only model.
    std::vector<std::string> required_model_names() const;
    bool reload_models_if_changed();
};

} // namespace ffa::app
