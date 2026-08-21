// Directional depth map used by the terrain and voxel-model lighting passes.
#pragma once

#include <cstdint>
#include <span>
#include <string>

struct SDL_GPUBuffer;
struct SDL_GPUCommandBuffer;
struct SDL_GPUDevice;
struct SDL_GPUGraphicsPipeline;
struct SDL_GPUSampler;
struct SDL_GPUTexture;

namespace ffa::render {

struct ShadowCaster {
    SDL_GPUBuffer* vertices    = nullptr;
    std::uint32_t vertex_count = 0;
};

class ShadowMap {
  public:
    ~ShadowMap();

    bool init(SDL_GPUDevice* device, std::string& error);
    void reset();
    bool render(SDL_GPUCommandBuffer* command, std::span<const ShadowCaster> terrain, SDL_GPUBuffer* models,
                std::uint32_t model_vertex_count, const float light_view_projection[16], std::string& error);

    SDL_GPUTexture* texture() const { return depth_; }
    SDL_GPUSampler* sampler() const { return sampler_; }

  private:
    bool create_pipeline(bool model_vertices, SDL_GPUGraphicsPipeline*& pipeline, std::string& error);

    static constexpr int kResolution           = 1024;
    SDL_GPUDevice* device_                     = nullptr;
    SDL_GPUGraphicsPipeline* terrain_pipeline_ = nullptr;
    SDL_GPUGraphicsPipeline* model_pipeline_   = nullptr;
    SDL_GPUTexture* depth_                     = nullptr;
    SDL_GPUSampler* sampler_                   = nullptr;
};

} // namespace ffa::render
