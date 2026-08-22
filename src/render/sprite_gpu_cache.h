// Persistent GPU resources for the native actor billboard pass.
#pragma once

#include <array>
#include <cstdint>
#include <span>

#include "world/diorama_mesh.h"

struct SDL_GPUBuffer;
struct SDL_GPUDevice;
struct SDL_GPUTexture;
struct SDL_GPUTransferBuffer;

namespace ffa::render {

inline constexpr std::size_t kSpriteRasterTransitionCapacity = 16;

struct SpriteRasterPaletteTransition {
    std::uint8_t first_scanline = 0;
    std::uint8_t last_scanline  = 0;
    std::array<float, 6 * 4 * 3> rgb{};
};

// Renderer-owned form of the native OBJ palette presentation. The static colours always supply
// palettes 6-7. During a DX raster effect, palettes 0-5 begin with `leading_rgb`, then select the
// latest ordered transition whose first scanline the original guest fragment Y has reached.
struct SpritePalettePresentation {
    std::array<float, 8 * 4 * 3> static_rgb{};
    std::array<float, 6 * 4 * 3> leading_rgb{};
    std::array<SpriteRasterPaletteTransition, kSpriteRasterTransitionCapacity> transitions{};
    std::uint8_t transition_count = 0;
    bool raster_active            = false;
};

// Exact std140-compatible payload consumed by sprite.frag.
struct SpritePaletteUniform {
    std::array<std::array<float, 4>, 32> static_colours{};
    std::array<std::array<float, 4>, 24> leading_colours{};
    std::array<std::array<float, 4>, kSpriteRasterTransitionCapacity * 24> transition_colours{};
    std::array<std::array<float, 4>, kSpriteRasterTransitionCapacity> transition_ranges{};
    std::array<float, 4> raster{}; // x: active; y: ordered transition count
};
static_assert(sizeof(SpritePaletteUniform) == 7312);

SpritePaletteUniform build_sprite_palette_uniform(const SpritePalettePresentation& presentation);

class SpriteGpuCache {
  public:
    static constexpr int kAtlasWidth  = 128;
    static constexpr int kAtlasHeight = 256;

    struct Stats {
        std::uint64_t vertex_buffer_allocations   = 0;
        std::uint64_t transfer_buffer_allocations = 0;
        std::uint64_t vertex_uploads              = 0;
        std::uint64_t atlas_uploads               = 0;
    };

    enum class UploadResult : std::uint8_t { kSuccess, kLocalFailure, kAcquireFailure, kSubmitFailure };

    SpriteGpuCache() = default;
    ~SpriteGpuCache();
    SpriteGpuCache(const SpriteGpuCache&)            = delete;
    SpriteGpuCache& operator=(const SpriteGpuCache&) = delete;

    void init(SDL_GPUDevice* device) { device_ = device; }
    void reset();

    UploadResult set(std::span<const world::SpriteVertex> vertices, std::span<const std::uint8_t> index_atlas,
                     std::uint64_t atlas_revision, const SpritePalettePresentation& palette);

    SDL_GPUBuffer* vertex_buffer() const { return vertex_buffer_; }
    SDL_GPUTexture* atlas() const { return atlas_; }
    std::uint32_t vertex_count() const { return vertex_count_; }
    const SpritePaletteUniform& palette() const { return palette_; }
    const Stats& stats() const { return stats_; }

  private:
    bool ensure_vertex_capacity(std::uint32_t bytes);
    bool ensure_transfer_capacity(std::uint32_t bytes);

    SDL_GPUDevice* device_                  = nullptr;
    SDL_GPUBuffer* vertex_buffer_           = nullptr;
    SDL_GPUTransferBuffer* transfer_buffer_ = nullptr;
    SDL_GPUTexture* atlas_                  = nullptr;
    SpritePaletteUniform palette_;
    std::uint32_t vertex_count_      = 0;
    std::uint32_t vertex_capacity_   = 0;
    std::uint32_t transfer_capacity_ = 0;
    std::uint64_t atlas_revision_    = 0;
    bool atlas_uploaded_             = false;
    Stats stats_;
};

} // namespace ffa::render
