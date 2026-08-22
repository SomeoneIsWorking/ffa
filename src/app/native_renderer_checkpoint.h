// Coherent persistence for SameBoy state plus native actor-presentation history.
#pragma once

#include <cstdint>
#include <filesystem>
#include <span>
#include <string>

#include "app/native_actors.h"
#include "app/native_obj_atlas.h"
#include "app/native_obj_palette.h"

namespace ffa::gb {
class Machine;
}

namespace ffa::app {

class NativeRendererState;

struct NativeRendererPresentationCheckpoint {
    NativeObjAtlasCheckpoint atlas;
    NativeObjPaletteCheckpoint palette;
    NativeActorCheckpoint actors;
};

// Owns the versioned sidecar file format. The sidecar is bound to both the exact executed ROM and
// the exact SameBoy state file; a stale or copied sidecar is refused before either live owner is
// mutated.
class NativeRendererCheckpointStore {
  public:
    static std::filesystem::path sidecar_path(const std::filesystem::path& state_path);

    bool write(const std::filesystem::path& state_path, std::span<const std::uint8_t> executed_rom,
               const NativeRendererPresentationCheckpoint& checkpoint, std::string& error) const;
    bool read(const std::filesystem::path& state_path, std::span<const std::uint8_t> executed_rom,
              NativeRendererPresentationCheckpoint& checkpoint, std::string& error) const;
};

// Orders guest and native persistence as one coherent operation. Component owners validate their
// own invariants; this coordinator validates both before replacing the guest timeline, then restores
// both native histories through no-fail owner methods.
class NativeRendererCheckpoint {
  public:
    NativeRendererCheckpoint(gb::Machine& machine, NativeRendererState& renderer,
                             std::span<const std::uint8_t> executed_rom);

    bool save(const std::filesystem::path& state_path, std::string& error) const;
    bool load(const std::filesystem::path& state_path, std::string& error);

  private:
    gb::Machine& machine_;
    NativeRendererState& renderer_;
    std::span<const std::uint8_t> rom_;
    NativeRendererCheckpointStore store_;
};

} // namespace ffa::app
