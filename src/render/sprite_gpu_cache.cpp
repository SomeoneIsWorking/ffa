#include "render/sprite_gpu_cache.h"

#include <SDL3/SDL.h>

#include <cstring>
#include <limits>

#include "lucent/log.h"

namespace ffa::render {
namespace {

template <std::size_t Colours>
void convert_rgb(std::span<const float, Colours * 3> source, std::span<std::array<float, 4>, Colours> destination) {
    for (std::size_t colour = 0; colour < Colours; ++colour) {
        destination[colour][0] = source[colour * 3 + 0];
        destination[colour][1] = source[colour * 3 + 1];
        destination[colour][2] = source[colour * 3 + 2];
        destination[colour][3] = 1.0f;
    }
}

} // namespace

SpritePaletteUniform build_sprite_palette_uniform(const SpritePalettePresentation& presentation) {
    SpritePaletteUniform uniform;
    convert_rgb<32>(presentation.static_rgb, uniform.static_colours);
    convert_rgb<24>(presentation.leading_rgb, uniform.leading_colours);
    for (std::size_t transition = 0; transition < presentation.transitions.size(); ++transition) {
        convert_rgb<24>(presentation.transitions[transition].rgb,
                        std::span<std::array<float, 4>, 24>(uniform.transition_colours.data() + transition * 24, 24));
        uniform.transition_ranges[transition][0] =
            static_cast<float>(presentation.transitions[transition].first_scanline);
        uniform.transition_ranges[transition][1] =
            static_cast<float>(presentation.transitions[transition].last_scanline);
    }
    uniform.raster[0] = presentation.raster_active ? 1.0f : 0.0f;
    uniform.raster[1] = static_cast<float>(presentation.transition_count);
    return uniform;
}

SpriteGpuCache::~SpriteGpuCache() { reset(); }

void SpriteGpuCache::reset() {
    if (device_) {
        if (vertex_buffer_) SDL_ReleaseGPUBuffer(device_, vertex_buffer_);
        if (transfer_buffer_) SDL_ReleaseGPUTransferBuffer(device_, transfer_buffer_);
        if (atlas_) SDL_ReleaseGPUTexture(device_, atlas_);
    }
    device_            = nullptr;
    vertex_buffer_     = nullptr;
    transfer_buffer_   = nullptr;
    atlas_             = nullptr;
    vertex_count_      = 0;
    vertex_capacity_   = 0;
    transfer_capacity_ = 0;
    atlas_revision_    = 0;
    atlas_uploaded_    = false;
}

bool SpriteGpuCache::ensure_vertex_capacity(std::uint32_t bytes) {
    if (bytes <= vertex_capacity_) return true;

    SDL_GPUBufferCreateInfo info{};
    info.usage            = SDL_GPU_BUFFERUSAGE_VERTEX;
    info.size             = bytes;
    SDL_GPUBuffer* buffer = SDL_CreateGPUBuffer(device_, &info);
    if (!buffer) {
        lucent::error("render", "could not grow sprite vertex buffer to {} bytes: {}", bytes, SDL_GetError());
        return false;
    }
    if (vertex_buffer_) SDL_ReleaseGPUBuffer(device_, vertex_buffer_);
    vertex_buffer_   = buffer;
    vertex_capacity_ = bytes;
    ++stats_.vertex_buffer_allocations;
    return true;
}

bool SpriteGpuCache::ensure_transfer_capacity(std::uint32_t bytes) {
    if (bytes <= transfer_capacity_) return true;

    SDL_GPUTransferBufferCreateInfo info{};
    info.usage                      = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    info.size                       = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &info);
    if (!transfer) {
        lucent::error("render", "could not grow sprite transfer buffer to {} bytes: {}", bytes, SDL_GetError());
        return false;
    }
    if (transfer_buffer_) SDL_ReleaseGPUTransferBuffer(device_, transfer_buffer_);
    transfer_buffer_   = transfer;
    transfer_capacity_ = bytes;
    ++stats_.transfer_buffer_allocations;
    return true;
}

SpriteGpuCache::UploadResult SpriteGpuCache::set(std::span<const world::SpriteVertex> vertices,
                                                 std::span<const std::uint8_t> index_atlas,
                                                 std::uint64_t atlas_revision,
                                                 const SpritePalettePresentation& palette) {
    vertex_count_ = 0;
    palette_      = build_sprite_palette_uniform(palette);

    // Static ROM-room renders intentionally contain no actors and therefore no native OBJ atlas.
    // There is nothing to validate or upload in that state; demanding a 32 KiB atlas for an empty
    // draw turned a successful room-only diagnostic into an error message on every invocation.
    if (vertices.empty() && index_atlas.empty()) return UploadResult::kSuccess;

    constexpr std::uint32_t atlas_bytes = kAtlasWidth * kAtlasHeight;
    const bool upload_atlas             = !atlas_uploaded_ || atlas_revision != atlas_revision_;
    const bool upload_vertices          = !vertices.empty();
    if (!upload_atlas && !upload_vertices) return UploadResult::kSuccess;
    if (upload_atlas && index_atlas.size() < atlas_bytes) {
        lucent::error("render", "sprite atlas is {} pixels, expected {} — characters not drawn", index_atlas.size(),
                      atlas_bytes);
        return UploadResult::kLocalFailure;
    }

    if (upload_atlas && !atlas_) {
        SDL_GPUTextureCreateInfo info{};
        info.type                 = SDL_GPU_TEXTURETYPE_2D;
        info.format               = SDL_GPU_TEXTUREFORMAT_R8_UNORM;
        info.usage                = SDL_GPU_TEXTUREUSAGE_SAMPLER;
        info.width                = kAtlasWidth;
        info.height               = kAtlasHeight;
        info.layer_count_or_depth = 1;
        info.num_levels           = 1;
        atlas_                    = SDL_CreateGPUTexture(device_, &info);
        if (!atlas_) {
            lucent::error("render", "could not create sprite atlas: {}", SDL_GetError());
            return UploadResult::kLocalFailure;
        }
    }

    constexpr auto max_upload = static_cast<std::size_t>(std::numeric_limits<std::uint32_t>::max());
    if (vertices.size() > max_upload / sizeof(world::SpriteVertex)) {
        lucent::error("render", "sprite upload is too large: {} vertices", vertices.size());
        return UploadResult::kLocalFailure;
    }
    const std::size_t vertex_bytes       = vertices.size() * sizeof(world::SpriteVertex);
    const std::size_t atlas_upload_bytes = upload_atlas ? atlas_bytes : 0U;
    if (vertex_bytes > max_upload - atlas_upload_bytes) {
        lucent::error("render", "sprite upload is too large: {} vertex bytes", vertex_bytes);
        return UploadResult::kLocalFailure;
    }
    const auto vbytes         = static_cast<std::uint32_t>(vertex_bytes);
    const auto transfer_bytes = static_cast<std::uint32_t>(vertex_bytes + atlas_upload_bytes);
    if (upload_vertices && !ensure_vertex_capacity(vbytes)) return UploadResult::kLocalFailure;
    if (!ensure_transfer_capacity(transfer_bytes)) return UploadResult::kLocalFailure;

    auto* destination = static_cast<std::uint8_t*>(SDL_MapGPUTransferBuffer(device_, transfer_buffer_, true));
    if (!destination) {
        lucent::error("render", "could not map sprite transfer buffer: {}", SDL_GetError());
        return UploadResult::kLocalFailure;
    }
    if (upload_vertices) std::memcpy(destination, vertices.data(), vbytes);
    if (upload_atlas) std::memcpy(destination + vbytes, index_atlas.data(), atlas_bytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer_buffer_);

    SDL_GPUCommandBuffer* command = SDL_AcquireGPUCommandBuffer(device_);
    if (!command) return UploadResult::kAcquireFailure;
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(command);
    if (upload_vertices) {
        SDL_GPUTransferBufferLocation source{transfer_buffer_, 0};
        SDL_GPUBufferRegion region{vertex_buffer_, 0, vbytes};
        SDL_UploadToGPUBuffer(copy, &source, &region, true);
    }
    if (upload_atlas) {
        SDL_GPUTextureTransferInfo source{};
        source.transfer_buffer = transfer_buffer_;
        source.offset          = vbytes;
        SDL_GPUTextureRegion region{};
        region.texture = atlas_;
        region.w       = kAtlasWidth;
        region.h       = kAtlasHeight;
        region.d       = 1;
        SDL_UploadToGPUTexture(copy, &source, &region, true);
    }
    SDL_EndGPUCopyPass(copy);
    if (!SDL_SubmitGPUCommandBuffer(command)) return UploadResult::kSubmitFailure;

    if (upload_vertices) {
        vertex_count_ = static_cast<std::uint32_t>(vertices.size());
        ++stats_.vertex_uploads;
    }
    if (upload_atlas) {
        atlas_revision_ = atlas_revision;
        atlas_uploaded_ = true;
        ++stats_.atlas_uploads;
    }
    return UploadResult::kSuccess;
}

} // namespace ffa::render
