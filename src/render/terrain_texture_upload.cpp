#include "render/terrain_texture_upload.h"

#include <SDL3/SDL.h>

#include <cstring>

namespace ffa::render {

void resolve_terrain_palette(std::array<float, 32 * 4>& destination, std::span<const float> source) {
    if (source.size() < 32 * 3) return;
    for (int i = 0; i < 32; ++i) {
        destination[static_cast<std::size_t>(i) * 4 + 0] = source[static_cast<std::size_t>(i) * 3 + 0];
        destination[static_cast<std::size_t>(i) * 4 + 1] = source[static_cast<std::size_t>(i) * 3 + 1];
        destination[static_cast<std::size_t>(i) * 4 + 2] = source[static_cast<std::size_t>(i) * 3 + 2];
        destination[static_cast<std::size_t>(i) * 4 + 3] = 1.0f;
    }
}

TerrainTextureUploadResult upload_terrain_texture(SDL_GPUDevice* device, SDL_GPUTexture* texture,
                                                  std::span<const std::uint8_t> pixels, int width, int height) {
    SDL_GPUTransferBufferCreateInfo transfer_info{};
    transfer_info.usage             = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    transfer_info.size              = static_cast<Uint32>(pixels.size());
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device, &transfer_info);
    if (transfer == nullptr) return TerrainTextureUploadResult::kAllocationFailure;

    void* destination = SDL_MapGPUTransferBuffer(device, transfer, false);
    if (destination == nullptr) {
        SDL_ReleaseGPUTransferBuffer(device, transfer);
        return TerrainTextureUploadResult::kAllocationFailure;
    }
    std::memcpy(destination, pixels.data(), pixels.size());
    SDL_UnmapGPUTransferBuffer(device, transfer);

    SDL_GPUCommandBuffer* command = SDL_AcquireGPUCommandBuffer(device);
    if (command == nullptr) {
        SDL_ReleaseGPUTransferBuffer(device, transfer);
        return TerrainTextureUploadResult::kAcquireFailure;
    }
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(command);
    SDL_GPUTextureTransferInfo source{};
    source.transfer_buffer = transfer;
    SDL_GPUTextureRegion destination_region{};
    destination_region.texture = texture;
    destination_region.w       = width;
    destination_region.h       = height;
    destination_region.d       = 1;
    SDL_UploadToGPUTexture(copy, &source, &destination_region, false);
    SDL_EndGPUCopyPass(copy);
    const bool submitted = SDL_SubmitGPUCommandBuffer(command);
    SDL_ReleaseGPUTransferBuffer(device, transfer);
    return submitted ? TerrainTextureUploadResult::kOk : TerrainTextureUploadResult::kSubmitFailure;
}

} // namespace ffa::render
