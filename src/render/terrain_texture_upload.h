#pragma once

#include <array>
#include <cstdint>
#include <span>

struct SDL_GPUDevice;
struct SDL_GPUTexture;

namespace ffa::render {

enum class TerrainTextureUploadResult : std::uint8_t { kOk, kAllocationFailure, kAcquireFailure, kSubmitFailure };

void resolve_terrain_palette(std::array<float, 32 * 4>& destination, std::span<const float> source);
TerrainTextureUploadResult upload_terrain_texture(SDL_GPUDevice* device, SDL_GPUTexture* texture,
                                                  std::span<const std::uint8_t> pixels, int width, int height);

} // namespace ffa::render
