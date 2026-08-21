#include "render/shadow_map.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <format>

#include "shadow_frag.h"
#include "shadow_vert.h"
#include "world/diorama_mesh.h"

namespace ffa::render {
namespace {

struct ShadowUniforms {
    float light_view_projection[16];
};

} // namespace

ShadowMap::~ShadowMap() { reset(); }

void ShadowMap::reset() {
    if (!device_) return;
    if (terrain_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, terrain_pipeline_);
    if (model_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, model_pipeline_);
    if (depth_) SDL_ReleaseGPUTexture(device_, depth_);
    if (sampler_) SDL_ReleaseGPUSampler(device_, sampler_);
    terrain_pipeline_ = nullptr;
    model_pipeline_   = nullptr;
    depth_            = nullptr;
    sampler_          = nullptr;
    device_           = nullptr;
}

bool ShadowMap::create_pipeline(bool model_vertices, SDL_GPUGraphicsPipeline*& pipeline, std::string& error) {
    SDL_GPUShaderCreateInfo shader_info{};
    shader_info.code                = kShadowVertSpv.data();
    shader_info.code_size           = kShadowVertSpv.size();
    shader_info.entrypoint          = "main";
    shader_info.format              = SDL_GPU_SHADERFORMAT_SPIRV;
    shader_info.stage               = SDL_GPU_SHADERSTAGE_VERTEX;
    shader_info.num_uniform_buffers = 1;
    SDL_GPUShader* vertex_shader    = SDL_CreateGPUShader(device_, &shader_info);
    shader_info.code                = kShadowFragSpv.data();
    shader_info.code_size           = kShadowFragSpv.size();
    shader_info.stage               = SDL_GPU_SHADERSTAGE_FRAGMENT;
    shader_info.num_uniform_buffers = 0;
    SDL_GPUShader* fragment_shader  = SDL_CreateGPUShader(device_, &shader_info);
    if (!vertex_shader || !fragment_shader) {
        error = std::format("shadow shader creation failed: {}", SDL_GetError());
        if (vertex_shader) SDL_ReleaseGPUShader(device_, vertex_shader);
        if (fragment_shader) SDL_ReleaseGPUShader(device_, fragment_shader);
        return false;
    }

    SDL_GPUVertexBufferDescription buffer{};
    buffer.slot       = 0;
    buffer.pitch      = model_vertices ? sizeof(world::ModelVertex) : sizeof(world::Vertex);
    buffer.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;
    SDL_GPUVertexAttribute position{0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};

    SDL_GPUGraphicsPipelineCreateInfo info{};
    info.vertex_shader                                 = vertex_shader;
    info.fragment_shader                               = fragment_shader;
    info.primitive_type                                = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    info.vertex_input_state.vertex_buffer_descriptions = &buffer;
    info.vertex_input_state.num_vertex_buffers         = 1;
    info.vertex_input_state.vertex_attributes          = &position;
    info.vertex_input_state.num_vertex_attributes      = 1;
    info.rasterizer_state.cull_mode                    = SDL_GPU_CULLMODE_NONE;
    info.depth_stencil_state.enable_depth_test         = true;
    info.depth_stencil_state.enable_depth_write        = true;
    info.depth_stencil_state.compare_op                = SDL_GPU_COMPAREOP_LESS;
    info.target_info.depth_stencil_format              = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    info.target_info.has_depth_stencil_target          = true;
    pipeline                                           = SDL_CreateGPUGraphicsPipeline(device_, &info);
    SDL_ReleaseGPUShader(device_, vertex_shader);
    SDL_ReleaseGPUShader(device_, fragment_shader);
    if (!pipeline) {
        error = std::format("shadow pipeline creation failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool ShadowMap::init(SDL_GPUDevice* device, std::string& error) {
    device_ = device;
    if (!create_pipeline(false, terrain_pipeline_, error) || !create_pipeline(true, model_pipeline_, error)) {
        return false;
    }

    SDL_GPUTextureCreateInfo texture{};
    texture.type                 = SDL_GPU_TEXTURETYPE_2D;
    texture.format               = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    texture.usage                = SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET | SDL_GPU_TEXTUREUSAGE_SAMPLER;
    texture.width                = kResolution;
    texture.height               = kResolution;
    texture.layer_count_or_depth = 1;
    texture.num_levels           = 1;
    depth_                       = SDL_CreateGPUTexture(device_, &texture);

    SDL_GPUSamplerCreateInfo sampler{};
    sampler.min_filter     = SDL_GPU_FILTER_NEAREST;
    sampler.mag_filter     = SDL_GPU_FILTER_NEAREST;
    sampler.address_mode_u = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    sampler.address_mode_v = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    sampler_               = SDL_CreateGPUSampler(device_, &sampler);
    if (!depth_ || !sampler_) {
        error = std::format("shadow map resource creation failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool ShadowMap::render(SDL_GPUCommandBuffer* command, std::span<const ShadowCaster> terrain, SDL_GPUBuffer* models,
                       std::uint32_t model_vertex_count, const float light_view_projection[16], std::string& error) {
    SDL_GPUDepthStencilTargetInfo depth_target{};
    depth_target.texture     = depth_;
    depth_target.clear_depth = 1.0f;
    depth_target.load_op     = SDL_GPU_LOADOP_CLEAR;
    depth_target.store_op    = SDL_GPU_STOREOP_STORE;
    SDL_GPURenderPass* pass  = SDL_BeginGPURenderPass(command, nullptr, 0, &depth_target);
    if (!pass) {
        error = std::format("shadow render pass failed: {}", SDL_GetError());
        return false;
    }

    ShadowUniforms uniforms{};
    std::copy_n(light_view_projection, 16, uniforms.light_view_projection);
    SDL_PushGPUVertexUniformData(command, 0, &uniforms, sizeof(uniforms));
    SDL_BindGPUGraphicsPipeline(pass, terrain_pipeline_);
    for (const ShadowCaster& caster : terrain) {
        SDL_GPUBufferBinding binding{caster.vertices, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &binding, 1);
        SDL_DrawGPUPrimitives(pass, caster.vertex_count, 1, 0, 0);
    }
    if (models && model_vertex_count > 0) {
        SDL_BindGPUGraphicsPipeline(pass, model_pipeline_);
        SDL_GPUBufferBinding binding{models, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &binding, 1);
        SDL_DrawGPUPrimitives(pass, model_vertex_count, 1, 0, 0);
    }
    SDL_EndGPURenderPass(pass);
    return true;
}

} // namespace ffa::render
