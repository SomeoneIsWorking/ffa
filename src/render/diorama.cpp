#include "render/diorama.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <cstring>
#include <format>

#include "diorama_frag.h"
#include "diorama_vert.h"
#include "lucent/log.h"
#include "model_frag.h"
#include "model_vert.h"
#include "post_frag.h"
#include "post_vert.h"
#include "render/lighting.h"
#include "render/projection.h"
#include "sprite_frag.h"
#include "sprite_vert.h"

namespace ffa::render {
namespace {

struct Uniforms {
    float view_proj[16];
    float light_dir[4];
    float look[4]; // x: directional amount, y: fog amount
    float camera_right[4];
    float shadow_view_proj[16];
};

struct PaletteBlock {
    float colour[32][4];
};

struct PostUniforms {
    float texel[4];
    float grade[4];
};

struct SpriteUniforms {
    float view_proj[16];
    float camera_right[4];
    float camera_up[4];
};

} // namespace

bool Diorama::lost_ = false;
std::string Diorama::lost_reason_;

void Diorama::latch_device_lost(std::string_view where) {
    if (lost_) return; // one-way: the FIRST fault is the one worth reading
    lost_        = true;
    lost_reason_ = std::string(where) + ": " + SDL_GetError();
    lucent::error("render",
                  "GPU DEVICE LOST at {} — {}. The renderer is now latched OFF for the whole "
                  "process and this run will end. The kernel is resetting the card; submitting "
                  "again is what turns one lost frame into a lost desktop session.",
                  where, SDL_GetError());
}

SDL_GPUCommandBuffer* Diorama::acquire(const char* where) {
    if (lost_) return nullptr;
    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    if (!cmd) latch_device_lost(where);
    return cmd;
}

bool Diorama::submit(SDL_GPUCommandBuffer* cmd, const char* where) {
    if (!SDL_SubmitGPUCommandBuffer(cmd)) {
        latch_device_lost(where);
        return false;
    }
    return true;
}

Diorama::~Diorama() {
    if (!device_) return;
    // ShadowMap is a value member, so its destructor normally runs after this body. Release its
    // device-owned resources now; otherwise SDL_DestroyGPUDevice below would leave it holding a
    // dangling device through which its destructor attempted to free them.
    shadow_map_.reset();
    for (const TerrainGpu& chunk : terrain_) {
        if (chunk.vertices) SDL_ReleaseGPUBuffer(device_, chunk.vertices);
        if (chunk.atlas) SDL_ReleaseGPUTexture(device_, chunk.atlas);
    }
    if (sprite_buffer_) SDL_ReleaseGPUBuffer(device_, sprite_buffer_);
    if (sprite_atlas_) SDL_ReleaseGPUTexture(device_, sprite_atlas_);
    if (sampler_) SDL_ReleaseGPUSampler(device_, sampler_);
    if (sampler_linear_) SDL_ReleaseGPUSampler(device_, sampler_linear_);
    if (sprite_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, sprite_pipeline_);
    if (model_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, model_pipeline_);
    if (model_buffer_) SDL_ReleaseGPUBuffer(device_, model_buffer_);
    if (post_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, post_pipeline_);
    if (scene_target_) SDL_ReleaseGPUTexture(device_, scene_target_);
    if (colour_target_) SDL_ReleaseGPUTexture(device_, colour_target_);
    if (depth_target_) SDL_ReleaseGPUTexture(device_, depth_target_);
    if (pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, pipeline_);
    if (window_) SDL_ReleaseWindowFromGPUDevice(device_, window_);
    SDL_DestroyGPUDevice(device_);
}

bool Diorama::init(SDL_Window* window, int width, int height, std::string& error) {
    width_  = width;
    height_ = height;
    window_ = window;

    // A GPU device needs the video subsystem even when rendering offscreen with no window.
    if (!SDL_WasInit(SDL_INIT_VIDEO) && !SDL_InitSubSystem(SDL_INIT_VIDEO)) {
        error = std::format("SDL video subsystem failed to start: {}", SDL_GetError());
        return false;
    }
    device_ = SDL_CreateGPUDevice(SDL_GPU_SHADERFORMAT_SPIRV, /*debug=*/false, nullptr);
    if (!device_) {
        error = std::format("SDL_CreateGPUDevice failed: {}", SDL_GetError());
        return false;
    }
    lucent::info("render", "GPU device: {}", SDL_GetGPUDeviceDriver(device_));

    if (window_ && !SDL_ClaimWindowForGPUDevice(device_, window_)) {
        error = std::format("SDL_ClaimWindowForGPUDevice failed: {}", SDL_GetError());
        return false;
    }
    if (!create_pipeline(error)) return false;
    if (!create_sprite_pipeline(error)) return false;
    if (!create_model_pipeline(error)) return false;
    if (!create_post_pipeline(error)) return false;
    if (!shadow_map_.init(device_, error)) return false;

    SDL_GPUTextureCreateInfo ci{};
    ci.type                 = SDL_GPU_TEXTURETYPE_2D;
    ci.format               = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
    ci.usage                = SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | SDL_GPU_TEXTUREUSAGE_SAMPLER;
    ci.width                = static_cast<Uint32>(width_);
    ci.height               = static_cast<Uint32>(height_);
    ci.layer_count_or_depth = 1;
    ci.num_levels           = 1;
    colour_target_          = SDL_CreateGPUTexture(device_, &ci);
    scene_target_           = SDL_CreateGPUTexture(device_, &ci);

    ci.format     = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    ci.usage      = SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET;
    depth_target_ = SDL_CreateGPUTexture(device_, &ci);

    if (!colour_target_ || !scene_target_ || !depth_target_) {
        error = std::format("could not create render targets: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool Diorama::create_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code                = kDioramaVertSpv.data();
    vs.code_size           = kDioramaVertSpv.size();
    vs.entrypoint          = "main";
    vs.format              = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage               = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex  = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code                 = kDioramaFragSpv.data();
    fs.code_size            = kDioramaFragSpv.size();
    fs.entrypoint           = "main";
    fs.format               = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage                = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers         = 2;
    fs.num_uniform_buffers  = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);

    if (!vertex || !fragment) {
        error = std::format("shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot       = 0;
    vb.pitch      = sizeof(world::Vertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;

    SDL_GPUVertexAttribute attrs[7]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 6};
    attrs[3] = {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 8};
    attrs[4] = {4, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 9};
    attrs[5] = {5, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 10};
    attrs[6] = {6, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 11};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader                                 = vertex;
    pi.fragment_shader                               = fragment;
    pi.primitive_type                                = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers         = 1;
    pi.vertex_input_state.vertex_attributes          = attrs;
    pi.vertex_input_state.num_vertex_attributes      = 7;
    pi.rasterizer_state.fill_mode                    = SDL_GPU_FILLMODE_FILL;
    pi.rasterizer_state.cull_mode                    = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test         = true;
    pi.depth_stencil_state.enable_depth_write        = true;
    pi.depth_stencil_state.compare_op                = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions         = &colour;
    pi.target_info.num_color_targets                 = 1;
    pi.target_info.depth_stencil_format              = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target          = true;

    pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!pipeline_) {
        error = std::format("SDL_CreateGPUGraphicsPipeline failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool Diorama::create_sprite_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code                = kSpriteVertSpv.data();
    vs.code_size           = kSpriteVertSpv.size();
    vs.entrypoint          = "main";
    vs.format              = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage               = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex  = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code                 = kSpriteFragSpv.data();
    fs.code_size            = kSpriteFragSpv.size();
    fs.entrypoint           = "main";
    fs.format               = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage                = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers         = 1;
    fs.num_uniform_buffers  = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("sprite shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot       = 0;
    vb.pitch      = sizeof(world::SpriteVertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;
    SDL_GPUVertexAttribute attrs[4]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 5};
    attrs[3] = {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 7};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
    // Contact shadows are the only translucent thing drawn; characters output alpha 1.
    colour.blend_state.enable_blend          = true;
    colour.blend_state.src_color_blendfactor = SDL_GPU_BLENDFACTOR_SRC_ALPHA;
    colour.blend_state.dst_color_blendfactor = SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
    colour.blend_state.color_blend_op        = SDL_GPU_BLENDOP_ADD;
    // Keep the target's alpha at 1: it is read back straight into a PNG, and letting a shadow's
    // 0.42 alpha through made the shadow render as a pale patch instead of a dark one.
    colour.blend_state.src_alpha_blendfactor = SDL_GPU_BLENDFACTOR_ZERO;
    colour.blend_state.dst_alpha_blendfactor = SDL_GPU_BLENDFACTOR_ONE;
    colour.blend_state.alpha_blend_op        = SDL_GPU_BLENDOP_ADD;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader                                 = vertex;
    pi.fragment_shader                               = fragment;
    pi.primitive_type                                = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers         = 1;
    pi.vertex_input_state.vertex_attributes          = attrs;
    pi.vertex_input_state.num_vertex_attributes      = 4;
    pi.rasterizer_state.cull_mode                    = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test         = true;
    pi.depth_stencil_state.enable_depth_write        = true;
    pi.depth_stencil_state.compare_op                = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions         = &colour;
    pi.target_info.num_color_targets                 = 1;
    pi.target_info.depth_stencil_format              = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target          = true;

    sprite_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!sprite_pipeline_) {
        error = std::format("sprite pipeline failed: {}", SDL_GetError());
        return false;
    }

    // Nearest neighbour: these are 8x8 Game Boy tiles and any filtering is a lie about the pixels.
    SDL_GPUSamplerCreateInfo si{};
    si.min_filter     = SDL_GPU_FILTER_NEAREST;
    si.mag_filter     = SDL_GPU_FILTER_NEAREST;
    si.address_mode_u = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    si.address_mode_v = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    sampler_          = SDL_CreateGPUSampler(device_, &si);

    // The post pass is the one place filtering is right: it resamples a finished frame, not tiles.
    si.min_filter   = SDL_GPU_FILTER_LINEAR;
    si.mag_filter   = SDL_GPU_FILTER_LINEAR;
    sampler_linear_ = SDL_CreateGPUSampler(device_, &si);
    return sampler_ != nullptr;
}

bool Diorama::create_model_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code                = kModelVertSpv.data();
    vs.code_size           = kModelVertSpv.size();
    vs.entrypoint          = "main";
    vs.format              = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage               = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex  = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code       = kModelFragSpv.data();
    fs.code_size  = kModelFragSpv.size();
    fs.entrypoint = "main";
    fs.format     = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage      = SDL_GPU_SHADERSTAGE_FRAGMENT;
    // One sampler is the shared directional shadow depth map. Model colour still arrives in the
    // vertices rather than from an invented texture.
    fs.num_samplers         = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("model shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot       = 0;
    vb.pitch      = sizeof(world::ModelVertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;
    SDL_GPUVertexAttribute attrs[4]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, sizeof(float) * 6};
    attrs[3] = {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 9};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader                                 = vertex;
    pi.fragment_shader                               = fragment;
    pi.primitive_type                                = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers         = 1;
    pi.vertex_input_state.vertex_attributes          = attrs;
    pi.vertex_input_state.num_vertex_attributes      = 4;
    // A model is closed geometry with only its outside faces emitted, so back faces are genuinely
    // never wanted — but culling them would hide a model woven inside out, and that is worth
    // seeing. NONE, like every other pass here.
    pi.rasterizer_state.cull_mode             = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test  = true;
    pi.depth_stencil_state.enable_depth_write = true;
    pi.depth_stencil_state.compare_op         = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions  = &colour;
    pi.target_info.num_color_targets          = 1;
    pi.target_info.depth_stencil_format       = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target   = true;

    model_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!model_pipeline_) {
        error = std::format("model pipeline failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

void Diorama::set_model_vertices(std::span<const world::ModelVertex> vertices) {
    if (lost_) return;
    model_vertex_count_ = 0;
    if (model_buffer_) {
        SDL_ReleaseGPUBuffer(device_, model_buffer_);
        model_buffer_ = nullptr;
    }
    if (vertices.empty()) return; // pass stays off; nothing blank is drawn through it

    const Uint32 bytes = static_cast<Uint32>(vertices.size() * sizeof(world::ModelVertex));
    SDL_GPUBufferCreateInfo bi{};
    bi.usage      = SDL_GPU_BUFFERUSAGE_VERTEX;
    bi.size       = bytes;
    model_buffer_ = SDL_CreateGPUBuffer(device_, &bi);

    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage                        = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    ti.size                         = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);
    std::memcpy(SDL_MapGPUTransferBuffer(device_, transfer, false), vertices.data(), bytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);

    SDL_GPUCommandBuffer* cmd = acquire("set_models upload");
    if (!cmd) {
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return;
    }
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTransferBufferLocation src{transfer, 0};
    SDL_GPUBufferRegion region{model_buffer_, 0, bytes};
    SDL_UploadToGPUBuffer(copy, &src, &region, false);
    SDL_EndGPUCopyPass(copy);
    submit(cmd, "set_models upload");
    SDL_ReleaseGPUTransferBuffer(device_, transfer);

    model_vertex_count_ = static_cast<Uint32>(vertices.size());
}

void Diorama::set_models(const world::RoomMesh& mesh) { set_model_vertices(mesh.model_vertices); }

void Diorama::set_sprites(const world::SpriteBatch& batch, std::span<const std::uint8_t> index_atlas,
                          std::span<const float> obj_palette_rgb) {
    if (lost_) return;
    sprite_vertex_count_ = 0;
    if (obj_palette_rgb.size() >= 32 * 3) {
        for (int i = 0; i < 32; ++i) {
            obj_palette_[i * 4 + 0] = obj_palette_rgb[i * 3 + 0];
            obj_palette_[i * 4 + 1] = obj_palette_rgb[i * 3 + 1];
            obj_palette_[i * 4 + 2] = obj_palette_rgb[i * 3 + 2];
            obj_palette_[i * 4 + 3] = 1.0f;
        }
    }
    if (batch.vertices.empty()) return;
    if (index_atlas.size() < static_cast<std::size_t>(kBgAtlasW) * kBgAtlasH) {
        lucent::error("render", "sprite atlas is {} pixels, expected {} — characters not drawn", index_atlas.size(),
                      kBgAtlasW * kBgAtlasH);
        return;
    }

    if (!sprite_atlas_) {
        SDL_GPUTextureCreateInfo ci{};
        ci.type                 = SDL_GPU_TEXTURETYPE_2D;
        ci.format               = SDL_GPU_TEXTUREFORMAT_R8_UNORM;
        ci.usage                = SDL_GPU_TEXTUREUSAGE_SAMPLER;
        ci.width                = kBgAtlasW;
        ci.height               = kBgAtlasH;
        ci.layer_count_or_depth = 1;
        ci.num_levels           = 1;
        sprite_atlas_           = SDL_CreateGPUTexture(device_, &ci);
    }

    const Uint32 vbytes = static_cast<Uint32>(batch.vertices.size() * sizeof(world::SpriteVertex));
    const Uint32 tbytes = kBgAtlasW * kBgAtlasH;
    if (sprite_buffer_) SDL_ReleaseGPUBuffer(device_, sprite_buffer_);
    SDL_GPUBufferCreateInfo bi{};
    bi.usage       = SDL_GPU_BUFFERUSAGE_VERTEX;
    bi.size        = vbytes;
    sprite_buffer_ = SDL_CreateGPUBuffer(device_, &bi);

    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage                        = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    ti.size                         = vbytes + tbytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);
    auto* dst                       = static_cast<std::uint8_t*>(SDL_MapGPUTransferBuffer(device_, transfer, false));
    std::memcpy(dst, batch.vertices.data(), vbytes);
    std::memcpy(dst + vbytes, index_atlas.data(), tbytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);

    SDL_GPUCommandBuffer* cmd = acquire("set_sprites upload");
    if (!cmd) {
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return;
    }
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTransferBufferLocation src{transfer, 0};
    SDL_GPUBufferRegion region{sprite_buffer_, 0, vbytes};
    SDL_UploadToGPUBuffer(copy, &src, &region, false);
    SDL_GPUTextureTransferInfo tsrc{};
    tsrc.transfer_buffer = transfer;
    tsrc.offset          = vbytes;
    SDL_GPUTextureRegion treg{};
    treg.texture = sprite_atlas_;
    treg.w       = kBgAtlasW;
    treg.h       = kBgAtlasH;
    treg.d       = 1;
    SDL_UploadToGPUTexture(copy, &tsrc, &treg, false);
    SDL_EndGPUCopyPass(copy);
    submit(cmd, "set_sprites upload");
    SDL_ReleaseGPUTransferBuffer(device_, transfer);

    sprite_vertex_count_ = static_cast<Uint32>(batch.vertices.size());
}

void Diorama::set_mesh(const world::RoomMesh& mesh, std::span<const std::uint8_t> index_atlas,
                       std::span<const float> palette_rgb) {
    WorldChunk chunk;
    chunk.mesh = std::shared_ptr<const world::RoomMesh>(&mesh, [](const world::RoomMesh*) {});
    chunk.tile_atlas.assign(index_atlas.begin(), index_atlas.end());
    chunk.palette_rgb.assign(palette_rgb.begin(), palette_rgb.end());
    set_world(std::span<const WorldChunk>(&chunk, 1));
}

void Diorama::set_world(std::span<const WorldChunk> chunks) {
    if (lost_) return;
    for (const TerrainGpu& old : terrain_) {
        if (old.vertices) SDL_ReleaseGPUBuffer(device_, old.vertices);
        if (old.atlas) SDL_ReleaseGPUTexture(device_, old.atlas);
    }
    terrain_.clear();

    std::vector<world::ModelVertex> models;
    for (const WorldChunk& source : chunks) {
        if (!source.mesh || source.mesh->vertices.empty()) continue;
        if (source.tile_atlas.size() < static_cast<std::size_t>(kBgAtlasW) * kBgAtlasH) {
            lucent::error("render", "world chunk atlas is {} pixels, expected {} — chunk skipped",
                          source.tile_atlas.size(), kBgAtlasW * kBgAtlasH);
            continue;
        }

        std::vector<world::Vertex> vertices = source.mesh->vertices;
        for (world::Vertex& vertex : vertices) {
            vertex.x += source.origin_x;
            vertex.z += source.origin_z;
        }
        for (world::ModelVertex vertex : source.mesh->model_vertices) {
            vertex.x += source.origin_x;
            vertex.z += source.origin_z;
            models.push_back(vertex);
        }

        TerrainGpu gpu;
        if (source.palette_rgb.size() >= 32 * 3) {
            for (int i = 0; i < 32; ++i) {
                gpu.palette[static_cast<std::size_t>(i) * 4 + 0] =
                    source.palette_rgb[static_cast<std::size_t>(i) * 3 + 0];
                gpu.palette[static_cast<std::size_t>(i) * 4 + 1] =
                    source.palette_rgb[static_cast<std::size_t>(i) * 3 + 1];
                gpu.palette[static_cast<std::size_t>(i) * 4 + 2] =
                    source.palette_rgb[static_cast<std::size_t>(i) * 3 + 2];
                gpu.palette[static_cast<std::size_t>(i) * 4 + 3] = 1.0f;
            }
        }

        SDL_GPUTextureCreateInfo texture_info{};
        texture_info.type                 = SDL_GPU_TEXTURETYPE_2D;
        texture_info.format               = SDL_GPU_TEXTUREFORMAT_R8_UNORM;
        texture_info.usage                = SDL_GPU_TEXTUREUSAGE_SAMPLER;
        texture_info.width                = kBgAtlasW;
        texture_info.height               = kBgAtlasH;
        texture_info.layer_count_or_depth = 1;
        texture_info.num_levels           = 1;
        gpu.atlas                         = SDL_CreateGPUTexture(device_, &texture_info);

        const Uint32 vertex_bytes  = static_cast<Uint32>(vertices.size() * sizeof(world::Vertex));
        const Uint32 texture_bytes = kBgAtlasW * kBgAtlasH;
        SDL_GPUBufferCreateInfo buffer_info{};
        buffer_info.usage = SDL_GPU_BUFFERUSAGE_VERTEX;
        buffer_info.size  = vertex_bytes;
        gpu.vertices      = SDL_CreateGPUBuffer(device_, &buffer_info);

        SDL_GPUTransferBufferCreateInfo transfer_info{};
        transfer_info.usage             = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
        transfer_info.size              = vertex_bytes + texture_bytes;
        SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &transfer_info);
        auto* destination = static_cast<std::uint8_t*>(SDL_MapGPUTransferBuffer(device_, transfer, false));
        std::memcpy(destination, vertices.data(), vertex_bytes);
        std::memcpy(destination + vertex_bytes, source.tile_atlas.data(), texture_bytes);
        SDL_UnmapGPUTransferBuffer(device_, transfer);

        SDL_GPUCommandBuffer* command = acquire("set_world upload");
        if (!command) {
            SDL_ReleaseGPUTransferBuffer(device_, transfer);
            if (gpu.vertices) SDL_ReleaseGPUBuffer(device_, gpu.vertices);
            if (gpu.atlas) SDL_ReleaseGPUTexture(device_, gpu.atlas);
            return;
        }
        SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(command);
        SDL_GPUTransferBufferLocation vertex_source{transfer, 0};
        SDL_GPUBufferRegion vertex_region{gpu.vertices, 0, vertex_bytes};
        SDL_UploadToGPUBuffer(copy, &vertex_source, &vertex_region, false);
        SDL_GPUTextureTransferInfo texture_source{};
        texture_source.transfer_buffer = transfer;
        texture_source.offset          = vertex_bytes;
        SDL_GPUTextureRegion texture_region{};
        texture_region.texture = gpu.atlas;
        texture_region.w       = kBgAtlasW;
        texture_region.h       = kBgAtlasH;
        texture_region.d       = 1;
        SDL_UploadToGPUTexture(copy, &texture_source, &texture_region, false);
        SDL_EndGPUCopyPass(copy);
        submit(command, "set_world upload");
        SDL_ReleaseGPUTransferBuffer(device_, transfer);

        gpu.vertex_count = static_cast<Uint32>(vertices.size());
        terrain_.push_back(gpu);
    }
    set_model_vertices(models);
    lucent::debug("render", "connected world upload: {} room chunk(s), {} model vertices", terrain_.size(),
                  models.size());
}

bool Diorama::create_post_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code               = kPostVertSpv.data();
    vs.code_size          = kPostVertSpv.size();
    vs.entrypoint         = "main";
    vs.format             = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage              = SDL_GPU_SHADERSTAGE_VERTEX;
    SDL_GPUShader* vertex = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code                 = kPostFragSpv.data();
    fs.code_size            = kPostFragSpv.size();
    fs.entrypoint           = "main";
    fs.format               = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage                = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers         = 1;
    fs.num_uniform_buffers  = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("post shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader                         = vertex;
    pi.fragment_shader                       = fragment;
    pi.primitive_type                        = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.rasterizer_state.cull_mode            = SDL_GPU_CULLMODE_NONE;
    pi.target_info.color_target_descriptions = &colour;
    pi.target_info.num_color_targets         = 1;

    post_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!post_pipeline_) {
        error = std::format("post pipeline failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool Diorama::render(const Camera& camera, const Look& look, const Grade& grade, std::string& error) {
    if (lost_) {
        error = "GPU device lost earlier this run (" + lost_reason_ + ") — not submitting again";
        return false;
    }
    if (terrain_.empty()) {
        error = "no geometry uploaded — refusing to present an empty frame as a render";
        return false;
    }

    const CameraBasis basis = camera_basis(camera);
    const float* right      = basis.right;

    float view[16], proj[16];
    make_view_matrix(basis, view);
    make_perspective_matrix(camera.fov_degrees, static_cast<float>(width_) / static_cast<float>(height_), 0.1f, 100.0f,
                            proj);

    Uniforms u{};
    multiply_matrices(proj, view, u.view_proj);
    const LightingFrame lighting =
        make_lighting_frame(camera, static_cast<float>(width_) / static_cast<float>(height_));
    std::copy_n(lighting.direction, 3, u.light_dir);
    std::copy_n(lighting.shadow_view_projection, 16, u.shadow_view_proj);
    u.look[0]         = look.directional;
    u.look[1]         = look.fog;
    u.look[2]         = look.cast_shadows;
    u.camera_right[0] = right[0];
    u.camera_right[1] = right[1];
    u.camera_right[2] = right[2];

    SDL_GPUCommandBuffer* cmd = acquire("render");
    if (!cmd) {
        error = lost_reason_;
        return false;
    }

    if (look.cast_shadows > 0.0f) {
        std::vector<ShadowCaster> shadow_casters;
        shadow_casters.reserve(terrain_.size());
        for (const TerrainGpu& chunk : terrain_) shadow_casters.push_back({chunk.vertices, chunk.vertex_count});
        if (!shadow_map_.render(cmd, shadow_casters, model_buffer_, model_vertex_count_, u.shadow_view_proj, error)) {
            return false;
        }
    }

    SDL_GPUColorTargetInfo colour{};
    colour.texture     = grade.enabled ? scene_target_ : colour_target_;
    colour.clear_color = {0.10f, 0.11f, 0.16f, 1.0f};
    colour.load_op     = SDL_GPU_LOADOP_CLEAR;
    colour.store_op    = SDL_GPU_STOREOP_STORE;

    SDL_GPUDepthStencilTargetInfo depth{};
    depth.texture     = depth_target_;
    depth.clear_depth = 1.0f;
    depth.load_op     = SDL_GPU_LOADOP_CLEAR;
    depth.store_op    = SDL_GPU_STOREOP_DONT_CARE;

    SDL_GPURenderPass* pass = SDL_BeginGPURenderPass(cmd, &colour, 1, &depth);
    SDL_BindGPUGraphicsPipeline(pass, pipeline_);
    SDL_PushGPUVertexUniformData(cmd, 0, &u, sizeof(u));
    for (const TerrainGpu& chunk : terrain_) {
        SDL_GPUBufferBinding binding{chunk.vertices, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &binding, 1);
        SDL_GPUTextureSamplerBinding samplers[2] = {{chunk.atlas, sampler_},
                                                    {shadow_map_.texture(), shadow_map_.sampler()}};
        SDL_BindGPUFragmentSamplers(pass, 0, samplers, 2);
        PaletteBlock pb{};
        std::memcpy(pb.colour, chunk.palette.data(), sizeof(pb.colour));
        SDL_PushGPUFragmentUniformData(cmd, 0, &pb, sizeof(pb));
        SDL_DrawGPUPrimitives(pass, chunk.vertex_count, 1, 0, 0);
    }

    if (model_vertex_count_ > 0 && model_pipeline_) {
        SDL_BindGPUGraphicsPipeline(pass, model_pipeline_);
        SDL_GPUBufferBinding mb{model_buffer_, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &mb, 1);
        SDL_GPUTextureSamplerBinding shadow_binding{shadow_map_.texture(), shadow_map_.sampler()};
        SDL_BindGPUFragmentSamplers(pass, 0, &shadow_binding, 1);
        SDL_PushGPUVertexUniformData(cmd, 0, &u, sizeof(u));
        SDL_DrawGPUPrimitives(pass, model_vertex_count_, 1, 0, 0);
    }

    if (sprite_vertex_count_ > 0 && sprite_atlas_) {
        SpriteUniforms su{};
        std::memcpy(su.view_proj, u.view_proj, sizeof(su.view_proj));
        su.camera_right[0] = right[0];
        su.camera_right[1] = right[1];
        su.camera_right[2] = right[2];
        su.camera_up[0]    = basis.up[0];
        su.camera_up[1]    = basis.up[1];
        su.camera_up[2]    = basis.up[2];
        SDL_BindGPUGraphicsPipeline(pass, sprite_pipeline_);
        SDL_GPUBufferBinding sb{sprite_buffer_, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &sb, 1);
        SDL_GPUTextureSamplerBinding tsb{sprite_atlas_, sampler_};
        SDL_BindGPUFragmentSamplers(pass, 0, &tsb, 1);
        PaletteBlock ob{};
        std::memcpy(ob.colour, obj_palette_, sizeof(ob.colour));
        SDL_PushGPUFragmentUniformData(cmd, 0, &ob, sizeof(ob));
        SDL_PushGPUVertexUniformData(cmd, 0, &su, sizeof(su));
        SDL_DrawGPUPrimitives(pass, sprite_vertex_count_, 1, 0, 0);
    }
    SDL_EndGPURenderPass(pass);

    // The grade: tilt-shift depth of field, bloom and vignette over the finished scene. This is
    // what separates a correct 3D room from an HD-2D one, and it is a separate pass so
    // `Grade{.enabled = false}` still yields the raw render to check against.
    if (grade.enabled) {
        SDL_GPUColorTargetInfo out{};
        out.texture             = colour_target_;
        out.load_op             = SDL_GPU_LOADOP_DONT_CARE;
        out.store_op            = SDL_GPU_STOREOP_STORE;
        SDL_GPURenderPass* post = SDL_BeginGPURenderPass(cmd, &out, 1, nullptr);
        SDL_BindGPUGraphicsPipeline(post, post_pipeline_);
        SDL_GPUTextureSamplerBinding sb{scene_target_, sampler_linear_};
        SDL_BindGPUFragmentSamplers(post, 0, &sb, 1);
        PostUniforms pu{};
        pu.texel[0] = 1.0f / static_cast<float>(width_);
        pu.texel[1] = 1.0f / static_cast<float>(height_);
        pu.texel[2] = grade.focus_centre;
        pu.texel[3] = grade.focus_half;
        pu.grade[0] = grade.blur_radius;
        pu.grade[1] = grade.bloom;
        pu.grade[2] = grade.bloom_threshold;
        pu.grade[3] = grade.vignette;
        SDL_PushGPUFragmentUniformData(cmd, 0, &pu, sizeof(pu));
        SDL_DrawGPUPrimitives(post, 3, 1, 0, 0);
        SDL_EndGPURenderPass(post);
    }
    if (!submit(cmd, "render")) {
        error = lost_reason_;
        return false;
    }

    return read_back(error);
}

bool Diorama::read_back(std::string& error) {
    const Uint32 bytes = static_cast<Uint32>(width_) * height_ * 4;
    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage                        = SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD;
    ti.size                         = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);

    SDL_GPUCommandBuffer* cmd = acquire("read_back");
    if (!cmd) {
        error = lost_reason_;
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return false;
    }
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTextureRegion region{};
    region.texture = colour_target_;
    region.w       = static_cast<Uint32>(width_);
    region.h       = static_cast<Uint32>(height_);
    region.d       = 1;
    SDL_GPUTextureTransferInfo dst{};
    dst.transfer_buffer = transfer;
    SDL_DownloadFromGPUTexture(copy, &region, &dst);
    SDL_EndGPUCopyPass(copy);

    SDL_GPUFence* fence = SDL_SubmitGPUCommandBufferAndAcquireFence(cmd);
    if (!fence) {
        latch_device_lost("read_back submit");
        error = lost_reason_;
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return false;
    }
    // POLLED WITH A DEADLINE, not SDL_WaitForGPUFences. That call has no timeout, so when the card
    // is being reset out from under us it does not return at all — and a process held open inside
    // the driver through a reset is exactly how a lost frame becomes a lost desktop. A wait that
    // outlasts the deadline is not slow, it is a hang, and it latches like any other fault.
    const std::uint64_t deadline = SDL_GetTicks() + kFenceTimeoutMs;
    while (!SDL_QueryGPUFence(device_, fence)) {
        if (SDL_GetTicks() > deadline) {
            SDL_SetError("fence did not signal within %llu ms", static_cast<unsigned long long>(kFenceTimeoutMs));
            latch_device_lost("read_back fence wait");
            error = lost_reason_;
            SDL_ReleaseGPUFence(device_, fence);
            SDL_ReleaseGPUTransferBuffer(device_, transfer);
            return false;
        }
        SDL_Delay(1);
    }
    SDL_ReleaseGPUFence(device_, fence);

    void* src = SDL_MapGPUTransferBuffer(device_, transfer, false);
    if (!src) {
        error = std::format("could not map readback buffer: {}", SDL_GetError());
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return false;
    }
    readback_.resize(static_cast<std::size_t>(width_) * height_);
    std::memcpy(readback_.data(), src, bytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);
    SDL_ReleaseGPUTransferBuffer(device_, transfer);
    return true;
}

} // namespace ffa::render
