// Everything the diorama needs loaded before it can draw a frame, found and loaded once.
//
// WHY THIS IS A TYPE AND NOT FOUR LOCALS. main.cpp built this set twice — once in the headless
// --diorama path and once in the live window path — as two verbatim copies of the same dozen
// lines. Two copies of a load sequence is two places to add the next asset kind to, and only the
// path someone happens to run tells you when one was missed.
//
// WHY THE SEARCH WALKS UP FROM TWO ROOTS. Room scenes and models are repo data; private generated
// terrain sits beside them under data/generated. Authored repo assets contain no game content;
// generated caches derived from the player's inputs remain private and gitignored. The
// binary can be run from anywhere, so the search walks up from the working directory AND from the
// executable. Every candidate is reported with its outcome, because a diorama that silently found
// no table renders a flat default and reads as a bug in the geometry rather than a missing file.
#pragma once

#include <filesystem>
#include <string>
#include <vector>

#include "world/aom_world_mesh.h"
#include "world/rom_data.h"
#include "world/room_scenes.h"
#include "world/vox_model.h"

namespace ffa::app {

struct SceneAssets {
    world::RomData rom;                   // map headers + metatile attributes, from the BASE image
    world::RoomSceneLibrary rooms;        // per-room placement plus selected terrain topology
    world::VoxLibrary models;             // hand-woven .vox models named by `model=`
    world::AomWorldMeshLibrary aom_world; // optional exact Vita SMDL triangles from private cache

    std::filesystem::path model_dir;

    // `rom_image` must be the BASE ROM, not the DX image: the DX patch edits the metatile tables,
    // so collision and terrain read from the patched image would be the wrong bytes.
    //
    // Returns false when the ROM or a present private AoM mesh cache is malformed. A missing room
    // scene or an unresolvable authored asset is reported loudly and left to fallbacks that invent
    // nothing; a malformed generated cache is refused instead of silently selecting older geometry.
    bool load(std::span<const std::uint8_t> rom_image, const std::filesystem::path& exe, std::string& error);

    // One authoritative set for initial loading and live reload. Keeping these paths on separate
    // name lists caused the first live frame to discard every pattern-only model.
    std::vector<std::string> required_model_names() const;
    bool reload_models_if_changed();
};

} // namespace ffa::app
