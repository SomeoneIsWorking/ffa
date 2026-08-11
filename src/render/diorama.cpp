#include "render/diorama.h"

#include <SDL3/SDL.h>

#include <cmath>
#include <cstring>
#include <format>

#include "diorama_frag.h"
#include "sprite_frag.h"
#include "art_vert.h"
#include "art_frag.h"
#include "model_vert.h"
#include "model_frag.h"
#include "post_vert.h"
#include "post_frag.h"
#include "sprite_vert.h"
#include "diorama_vert.h"
#include "lucent/log.h"

namespace ffa::render {
namespace {

struct Uniforms {
    float view_proj[16];
    float light_dir[4];
    float look[4];        // x: directional amount, y: fog amount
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
};

void mat_identity(float m[16]) {
    std::memset(m, 0, sizeof(float) * 16);
    m[0] = m[5] = m[10] = m[15] = 1.0f;
}

void mat_mul(const float a[16], const float b[16], float out[16]) {
    float t[16];
    for (int c = 0; c < 4; ++c) {
        for (int r = 0; r < 4; ++r) {
            t[c * 4 + r] = a[0 * 4 + r] * b[c * 4 + 0] + a[1 * 4 + r] * b[c * 4 + 1] +
                           a[2 * 4 + r] * b[c * 4 + 2] + a[3 * 4 + r] * b[c * 4 + 3];
        }
    }
    std::memcpy(out, t, sizeof(t));
}

// Right-handed look-at, column-major, from a basis that has already been resolved.
void mat_look_at(const CameraBasis& b, float out[16]) {
    const float* eye = b.eye;
    const float* f = b.forward;
    const float* s = b.right;
    const float* u = b.up;
    mat_identity(out);
    out[0] = s[0];  out[4] = s[1];  out[8] = s[2];
    out[1] = u[0];  out[5] = u[1];  out[9] = u[2];
    out[2] = -f[0]; out[6] = -f[1]; out[10] = -f[2];
    out[12] = -(s[0] * eye[0] + s[1] * eye[1] + s[2] * eye[2]);
    out[13] = -(u[0] * eye[0] + u[1] * eye[1] + u[2] * eye[2]);
    out[14] = f[0] * eye[0] + f[1] * eye[1] + f[2] * eye[2];
}

// Perspective for SDL_GPU's clip space: depth 0..1, +Y up.
//
// This used to negate Y "for Vulkan's Y-down NDC". That rendered the whole scene vertically
// mirrored, which is not obvious in a symmetric room: it reads as a plausible diorama with the
// light coming from the wrong side. It was caught against the game's own frame — the two
// characters sit at OAM y=32, i.e. two metatiles from the FAR wall, and they were drawn against
// the near wall; the rocks were mirrored the same way.
void mat_perspective(float fov_deg, float aspect, float znear, float zfar, float out[16]) {
    const float t = 1.0f / std::tan(fov_deg * 3.14159265f / 360.0f);
    std::memset(out, 0, sizeof(float) * 16);
    out[0] = t / aspect;
    out[5] = t;
    out[10] = zfar / (znear - zfar);
    out[11] = -1.0f;
    out[14] = (znear * zfar) / (znear - zfar);
}

}  // namespace

CameraBasis camera_basis(const Camera& camera) {
    const float pitch = camera.pitch_degrees * 3.14159265f / 180.0f;
    const float yaw = camera.yaw_degrees * 3.14159265f / 180.0f;
    CameraBasis b{};
    // The orbit direction from the target out to the eye. At yaw 0 this is +z, which is where the
    // room camera has always sat and what "facing the camera" means everywhere else in the port.
    const float orbit[3] = {std::cos(pitch) * std::sin(yaw), std::sin(pitch),
                            std::cos(pitch) * std::cos(yaw)};
    // distance 0 is first person: the eye IS the target, and the same pitch and yaw then say which
    // way it looks instead of where it stands. ONE formula for both — a separate first-person
    // branch is how two definitions of the same two angles drift apart.
    b.eye[0] = camera.target_x + orbit[0] * camera.distance;
    b.eye[1] = camera.target_y + orbit[1] * camera.distance;
    b.eye[2] = camera.target_z + orbit[2] * camera.distance;
    for (int i = 0; i < 3; ++i) b.forward[i] = -orbit[i];

    // Right comes from the YAW ALONE, and up is then right x forward. Crossing forward with (0,1,0)
    // instead says the same thing at every pitch except straight down, where it is the ZERO vector:
    // the divisions that followed produced NaN and the whole frame — geometry and sprites — came
    // out blank. That was not a corner case, because --camera 90,... is the documented way to
    // compare the diorama against the game's own top-down picture. Yaw-derived, there is no
    // degenerate direction at all, and looking straight down puts north at the top of the screen.
    //
    // A character stands upright, so its billboard turns about the world's y axis only: this same
    // horizontal right is what the sprite shader offsets along. (It must not be pulled out of
    // view_proj either — those rows carry the projection scale as well as the basis, which is what
    // made the first sprites lie flat instead of standing up.)
    b.right[0] = std::cos(yaw);
    b.right[1] = 0.0f;
    b.right[2] = -std::sin(yaw);
    b.up[0] = b.right[1] * b.forward[2] - b.right[2] * b.forward[1];
    b.up[1] = b.right[2] * b.forward[0] - b.right[0] * b.forward[2];
    b.up[2] = b.right[0] * b.forward[1] - b.right[1] * b.forward[0];
    return b;
}

Diorama::~Diorama() {
    if (!device_) return;
    if (vertex_buffer_) SDL_ReleaseGPUBuffer(device_, vertex_buffer_);
    if (sprite_buffer_) SDL_ReleaseGPUBuffer(device_, sprite_buffer_);
    if (sprite_atlas_) SDL_ReleaseGPUTexture(device_, sprite_atlas_);
    if (tile_atlas_) SDL_ReleaseGPUTexture(device_, tile_atlas_);
    if (sampler_) SDL_ReleaseGPUSampler(device_, sampler_);
    if (sampler_linear_) SDL_ReleaseGPUSampler(device_, sampler_linear_);
    if (sprite_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, sprite_pipeline_);
    if (art_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, art_pipeline_);
    if (model_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, model_pipeline_);
    if (model_buffer_) SDL_ReleaseGPUBuffer(device_, model_buffer_);
    if (art_atlas_) SDL_ReleaseGPUTexture(device_, art_atlas_);
    if (art_buffer_) SDL_ReleaseGPUBuffer(device_, art_buffer_);
    if (post_pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, post_pipeline_);
    if (scene_target_) SDL_ReleaseGPUTexture(device_, scene_target_);
    if (colour_target_) SDL_ReleaseGPUTexture(device_, colour_target_);
    if (depth_target_) SDL_ReleaseGPUTexture(device_, depth_target_);
    if (pipeline_) SDL_ReleaseGPUGraphicsPipeline(device_, pipeline_);
    if (window_) SDL_ReleaseWindowFromGPUDevice(device_, window_);
    SDL_DestroyGPUDevice(device_);
}

bool Diorama::init(SDL_Window* window, int width, int height, std::string& error) {
    width_ = width;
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
    if (!create_art_pipeline(error)) return false;
    if (!create_model_pipeline(error)) return false;
    if (!create_post_pipeline(error)) return false;

    SDL_GPUTextureCreateInfo ci{};
    ci.type = SDL_GPU_TEXTURETYPE_2D;
    ci.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
    ci.usage = SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | SDL_GPU_TEXTUREUSAGE_SAMPLER;
    ci.width = static_cast<Uint32>(width_);
    ci.height = static_cast<Uint32>(height_);
    ci.layer_count_or_depth = 1;
    ci.num_levels = 1;
    colour_target_ = SDL_CreateGPUTexture(device_, &ci);
    scene_target_ = SDL_CreateGPUTexture(device_, &ci);

    ci.format = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    ci.usage = SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET;
    depth_target_ = SDL_CreateGPUTexture(device_, &ci);

    if (!colour_target_ || !scene_target_ || !depth_target_) {
        error = std::format("could not create render targets: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool Diorama::create_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code = kDioramaVertSpv.data();
    vs.code_size = kDioramaVertSpv.size();
    vs.entrypoint = "main";
    vs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code = kDioramaFragSpv.data();
    fs.code_size = kDioramaFragSpv.size();
    fs.entrypoint = "main";
    fs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers = 1;
    fs.num_uniform_buffers = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);

    if (!vertex || !fragment) {
        error = std::format("shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot = 0;
    vb.pitch = sizeof(world::Vertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;

    SDL_GPUVertexAttribute attrs[5]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 6};
    attrs[3] = {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 8};
    attrs[4] = {4, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 9};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader = vertex;
    pi.fragment_shader = fragment;
    pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers = 1;
    pi.vertex_input_state.vertex_attributes = attrs;
    pi.vertex_input_state.num_vertex_attributes = 5;
    pi.rasterizer_state.fill_mode = SDL_GPU_FILLMODE_FILL;
    pi.rasterizer_state.cull_mode = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test = true;
    pi.depth_stencil_state.enable_depth_write = true;
    pi.depth_stencil_state.compare_op = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions = &colour;
    pi.target_info.num_color_targets = 1;
    pi.target_info.depth_stencil_format = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target = true;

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
    vs.code = kSpriteVertSpv.data();
    vs.code_size = kSpriteVertSpv.size();
    vs.entrypoint = "main";
    vs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code = kSpriteFragSpv.data();
    fs.code_size = kSpriteFragSpv.size();
    fs.entrypoint = "main";
    fs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers = 1;
    fs.num_uniform_buffers = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("sprite shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot = 0;
    vb.pitch = sizeof(world::SpriteVertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;
    SDL_GPUVertexAttribute attrs[4]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 5};
    attrs[3] = {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 7};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
    // Contact shadows are the only translucent thing drawn; characters output alpha 1.
    colour.blend_state.enable_blend = true;
    colour.blend_state.src_color_blendfactor = SDL_GPU_BLENDFACTOR_SRC_ALPHA;
    colour.blend_state.dst_color_blendfactor = SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
    colour.blend_state.color_blend_op = SDL_GPU_BLENDOP_ADD;
    // Keep the target's alpha at 1: it is read back straight into a PNG, and letting a shadow's
    // 0.42 alpha through made the shadow render as a pale patch instead of a dark one.
    colour.blend_state.src_alpha_blendfactor = SDL_GPU_BLENDFACTOR_ZERO;
    colour.blend_state.dst_alpha_blendfactor = SDL_GPU_BLENDFACTOR_ONE;
    colour.blend_state.alpha_blend_op = SDL_GPU_BLENDOP_ADD;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader = vertex;
    pi.fragment_shader = fragment;
    pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers = 1;
    pi.vertex_input_state.vertex_attributes = attrs;
    pi.vertex_input_state.num_vertex_attributes = 4;
    pi.rasterizer_state.cull_mode = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test = true;
    pi.depth_stencil_state.enable_depth_write = true;
    pi.depth_stencil_state.compare_op = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions = &colour;
    pi.target_info.num_color_targets = 1;
    pi.target_info.depth_stencil_format = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target = true;

    sprite_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!sprite_pipeline_) {
        error = std::format("sprite pipeline failed: {}", SDL_GetError());
        return false;
    }

    // Nearest neighbour: these are 8x8 Game Boy tiles and any filtering is a lie about the pixels.
    SDL_GPUSamplerCreateInfo si{};
    si.min_filter = SDL_GPU_FILTER_NEAREST;
    si.mag_filter = SDL_GPU_FILTER_NEAREST;
    si.address_mode_u = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    si.address_mode_v = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    sampler_ = SDL_CreateGPUSampler(device_, &si);

    // The post pass is the one place filtering is right: it resamples a finished frame, not tiles.
    si.min_filter = SDL_GPU_FILTER_LINEAR;
    si.mag_filter = SDL_GPU_FILTER_LINEAR;
    sampler_linear_ = SDL_CreateGPUSampler(device_, &si);
    return sampler_ != nullptr;
}



bool Diorama::create_model_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code = kModelVertSpv.data();
    vs.code_size = kModelVertSpv.size();
    vs.entrypoint = "main";
    vs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code = kModelFragSpv.data();
    fs.code_size = kModelFragSpv.size();
    fs.entrypoint = "main";
    fs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage = SDL_GPU_SHADERSTAGE_FRAGMENT;
    // No samplers and no fragment uniforms: a woven model's colour arrives in its vertices.
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("model shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot = 0;
    vb.pitch = sizeof(world::ModelVertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;
    SDL_GPUVertexAttribute attrs[4]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, sizeof(float) * 6};
    attrs[3] = {3, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 9};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader = vertex;
    pi.fragment_shader = fragment;
    pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers = 1;
    pi.vertex_input_state.vertex_attributes = attrs;
    pi.vertex_input_state.num_vertex_attributes = 4;
    // A model is closed geometry with only its outside faces emitted, so back faces are genuinely
    // never wanted — but culling them would hide a model woven inside out, and that is worth
    // seeing. NONE, like every other pass here.
    pi.rasterizer_state.cull_mode = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test = true;
    pi.depth_stencil_state.enable_depth_write = true;
    pi.depth_stencil_state.compare_op = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions = &colour;
    pi.target_info.num_color_targets = 1;
    pi.target_info.depth_stencil_format = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target = true;

    model_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!model_pipeline_) {
        error = std::format("model pipeline failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool Diorama::create_art_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code = kArtVertSpv.data();
    vs.code_size = kArtVertSpv.size();
    vs.entrypoint = "main";
    vs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage = SDL_GPU_SHADERSTAGE_VERTEX;
    vs.num_uniform_buffers = 1;
    SDL_GPUShader* vertex = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code = kArtFragSpv.data();
    fs.code_size = kArtFragSpv.size();
    fs.entrypoint = "main";
    fs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers = 1;
    fs.num_uniform_buffers = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("art shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUVertexBufferDescription vb{};
    vb.slot = 0;
    vb.pitch = sizeof(world::ArtVertex);
    vb.input_rate = SDL_GPU_VERTEXINPUTRATE_VERTEX;
    SDL_GPUVertexAttribute attrs[3]{};
    attrs[0] = {0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, 0};
    attrs[1] = {1, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, sizeof(float) * 3};
    attrs[2] = {2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT, sizeof(float) * 5};

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
    // No blending: the shader alpha-TESTS instead, so artwork writes depth honestly and two pieces
    // that overlap sort by depth rather than by submission order.

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader = vertex;
    pi.fragment_shader = fragment;
    pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.vertex_input_state.vertex_buffer_descriptions = &vb;
    pi.vertex_input_state.num_vertex_buffers = 1;
    pi.vertex_input_state.vertex_attributes = attrs;
    pi.vertex_input_state.num_vertex_attributes = 3;
    // Both faces: a standing picture seen from behind should still be there, not vanish.
    pi.rasterizer_state.cull_mode = SDL_GPU_CULLMODE_NONE;
    pi.depth_stencil_state.enable_depth_test = true;
    pi.depth_stencil_state.enable_depth_write = true;
    pi.depth_stencil_state.compare_op = SDL_GPU_COMPAREOP_LESS;
    pi.target_info.color_target_descriptions = &colour;
    pi.target_info.num_color_targets = 1;
    pi.target_info.depth_stencil_format = SDL_GPU_TEXTUREFORMAT_D16_UNORM;
    pi.target_info.has_depth_stencil_target = true;

    art_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!art_pipeline_) {
        error = std::format("art pipeline failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

void Diorama::set_art(const world::RoomMesh& mesh, std::span<const std::uint32_t> atlas,
                      int atlas_w, int atlas_h) {
    art_vertex_count_ = 0;
    if (mesh.art_vertices.empty()) return;
    if (atlas.size() < static_cast<std::size_t>(atlas_w) * atlas_h || atlas_w <= 0 ||
        atlas_h <= 0) {
        // Quads exist but their artwork does not. Refuse rather than draw them against whatever
        // the texture happened to hold — untextured artwork looks like a drawing mistake.
        lucent::error("render",
                      "{} art quad(s) but the atlas is {}x{} with {} pixels — artwork NOT drawn",
                      mesh.art_vertices.size() / 6, atlas_w, atlas_h, atlas.size());
        return;
    }

    if (art_atlas_) { SDL_ReleaseGPUTexture(device_, art_atlas_); art_atlas_ = nullptr; }
    SDL_GPUTextureCreateInfo ci{};
    ci.type = SDL_GPU_TEXTURETYPE_2D;
    ci.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
    ci.usage = SDL_GPU_TEXTUREUSAGE_SAMPLER;
    ci.width = static_cast<Uint32>(atlas_w);
    ci.height = static_cast<Uint32>(atlas_h);
    ci.layer_count_or_depth = 1;
    ci.num_levels = 1;
    art_atlas_ = SDL_CreateGPUTexture(device_, &ci);

    const Uint32 vbytes =
        static_cast<Uint32>(mesh.art_vertices.size() * sizeof(world::ArtVertex));
    const Uint32 tbytes = static_cast<Uint32>(atlas_w * atlas_h * 4);
    if (art_buffer_) SDL_ReleaseGPUBuffer(device_, art_buffer_);
    SDL_GPUBufferCreateInfo bi{};
    bi.usage = SDL_GPU_BUFFERUSAGE_VERTEX;
    bi.size = vbytes;
    art_buffer_ = SDL_CreateGPUBuffer(device_, &bi);

    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    ti.size = vbytes + tbytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);
    auto* dst = static_cast<std::uint8_t*>(SDL_MapGPUTransferBuffer(device_, transfer, false));
    std::memcpy(dst, mesh.art_vertices.data(), vbytes);
    std::memcpy(dst + vbytes, atlas.data(), tbytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);

    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTransferBufferLocation src{transfer, 0};
    SDL_GPUBufferRegion region{art_buffer_, 0, vbytes};
    SDL_UploadToGPUBuffer(copy, &src, &region, false);
    SDL_GPUTextureTransferInfo tsrc{};
    tsrc.transfer_buffer = transfer;
    tsrc.offset = vbytes;
    SDL_GPUTextureRegion treg{};
    treg.texture = art_atlas_;
    treg.w = static_cast<Uint32>(atlas_w);
    treg.h = static_cast<Uint32>(atlas_h);
    treg.d = 1;
    SDL_UploadToGPUTexture(copy, &tsrc, &treg, false);
    SDL_EndGPUCopyPass(copy);
    SDL_SubmitGPUCommandBuffer(cmd);
    SDL_ReleaseGPUTransferBuffer(device_, transfer);

    art_vertex_count_ = static_cast<Uint32>(mesh.art_vertices.size());
}

void Diorama::set_models(const world::RoomMesh& mesh) {
    model_vertex_count_ = 0;
    if (mesh.model_vertices.empty()) return;   // pass stays off; nothing blank is drawn through it

    const Uint32 bytes =
        static_cast<Uint32>(mesh.model_vertices.size() * sizeof(world::ModelVertex));
    if (model_buffer_) SDL_ReleaseGPUBuffer(device_, model_buffer_);
    SDL_GPUBufferCreateInfo bi{};
    bi.usage = SDL_GPU_BUFFERUSAGE_VERTEX;
    bi.size = bytes;
    model_buffer_ = SDL_CreateGPUBuffer(device_, &bi);

    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    ti.size = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);
    std::memcpy(SDL_MapGPUTransferBuffer(device_, transfer, false), mesh.model_vertices.data(),
                bytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);

    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTransferBufferLocation src{transfer, 0};
    SDL_GPUBufferRegion region{model_buffer_, 0, bytes};
    SDL_UploadToGPUBuffer(copy, &src, &region, false);
    SDL_EndGPUCopyPass(copy);
    SDL_SubmitGPUCommandBuffer(cmd);
    SDL_ReleaseGPUTransferBuffer(device_, transfer);

    model_vertex_count_ = static_cast<Uint32>(mesh.model_vertices.size());
}

void Diorama::set_sprites(const world::SpriteBatch& batch,
                          std::span<const std::uint8_t> index_atlas,
                          std::span<const float> obj_palette_rgb) {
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
        lucent::error("render", "sprite atlas is {} pixels, expected {} — characters not drawn",
                      index_atlas.size(), kBgAtlasW * kBgAtlasH);
        return;
    }

    if (!sprite_atlas_) {
        SDL_GPUTextureCreateInfo ci{};
        ci.type = SDL_GPU_TEXTURETYPE_2D;
        ci.format = SDL_GPU_TEXTUREFORMAT_R8_UNORM;
        ci.usage = SDL_GPU_TEXTUREUSAGE_SAMPLER;
        ci.width = kBgAtlasW;
        ci.height = kBgAtlasH;
        ci.layer_count_or_depth = 1;
        ci.num_levels = 1;
        sprite_atlas_ = SDL_CreateGPUTexture(device_, &ci);
    }

    const Uint32 vbytes = static_cast<Uint32>(batch.vertices.size() * sizeof(world::SpriteVertex));
    const Uint32 tbytes = kBgAtlasW * kBgAtlasH;
    if (sprite_buffer_) SDL_ReleaseGPUBuffer(device_, sprite_buffer_);
    SDL_GPUBufferCreateInfo bi{};
    bi.usage = SDL_GPU_BUFFERUSAGE_VERTEX;
    bi.size = vbytes;
    sprite_buffer_ = SDL_CreateGPUBuffer(device_, &bi);

    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    ti.size = vbytes + tbytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);
    auto* dst = static_cast<std::uint8_t*>(SDL_MapGPUTransferBuffer(device_, transfer, false));
    std::memcpy(dst, batch.vertices.data(), vbytes);
    std::memcpy(dst + vbytes, index_atlas.data(), tbytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);

    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTransferBufferLocation src{transfer, 0};
    SDL_GPUBufferRegion region{sprite_buffer_, 0, vbytes};
    SDL_UploadToGPUBuffer(copy, &src, &region, false);
    SDL_GPUTextureTransferInfo tsrc{};
    tsrc.transfer_buffer = transfer;
    tsrc.offset = vbytes;
    SDL_GPUTextureRegion treg{};
    treg.texture = sprite_atlas_;
    treg.w = kBgAtlasW;
    treg.h = kBgAtlasH;
    treg.d = 1;
    SDL_UploadToGPUTexture(copy, &tsrc, &treg, false);
    SDL_EndGPUCopyPass(copy);
    SDL_SubmitGPUCommandBuffer(cmd);
    SDL_ReleaseGPUTransferBuffer(device_, transfer);

    sprite_vertex_count_ = static_cast<Uint32>(batch.vertices.size());
}

void Diorama::set_mesh(const world::RoomMesh& mesh, std::span<const std::uint8_t> index_atlas,
                       std::span<const float> palette_rgb) {
    if (palette_rgb.size() >= 32 * 3) {
        for (int i = 0; i < 32; ++i) {
            palette_[i * 4 + 0] = palette_rgb[i * 3 + 0];
            palette_[i * 4 + 1] = palette_rgb[i * 3 + 1];
            palette_[i * 4 + 2] = palette_rgb[i * 3 + 2];
            palette_[i * 4 + 3] = 1.0f;
        }
    }
    if (index_atlas.size() >= static_cast<std::size_t>(kBgAtlasW) * kBgAtlasH) {
        if (!tile_atlas_) {
            SDL_GPUTextureCreateInfo ci{};
            ci.type = SDL_GPU_TEXTURETYPE_2D;
            ci.format = SDL_GPU_TEXTUREFORMAT_R8_UNORM;
            ci.usage = SDL_GPU_TEXTUREUSAGE_SAMPLER;
            ci.width = kBgAtlasW;
            ci.height = kBgAtlasH;
            ci.layer_count_or_depth = 1;
            ci.num_levels = 1;
            tile_atlas_ = SDL_CreateGPUTexture(device_, &ci);
        }
        const Uint32 tbytes = kBgAtlasW * kBgAtlasH;
        SDL_GPUTransferBufferCreateInfo ti{};
        ti.usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
        ti.size = tbytes;
        SDL_GPUTransferBuffer* tb = SDL_CreateGPUTransferBuffer(device_, &ti);
        std::memcpy(SDL_MapGPUTransferBuffer(device_, tb, false), index_atlas.data(), tbytes);
        SDL_UnmapGPUTransferBuffer(device_, tb);
        SDL_GPUCommandBuffer* c = SDL_AcquireGPUCommandBuffer(device_);
        SDL_GPUCopyPass* cp = SDL_BeginGPUCopyPass(c);
        SDL_GPUTextureTransferInfo src{};
        src.transfer_buffer = tb;
        SDL_GPUTextureRegion reg{};
        reg.texture = tile_atlas_;
        reg.w = kBgAtlasW;
        reg.h = kBgAtlasH;
        reg.d = 1;
        SDL_UploadToGPUTexture(cp, &src, &reg, false);
        SDL_EndGPUCopyPass(cp);
        SDL_SubmitGPUCommandBuffer(c);
        SDL_ReleaseGPUTransferBuffer(device_, tb);
    }

    if (mesh.vertices.empty()) {
        lucent::error("render", "empty mesh — nothing will be drawn");
        vertex_count_ = 0;
        return;
    }
    const Uint32 bytes = static_cast<Uint32>(mesh.vertices.size() * sizeof(world::Vertex));
    if (vertex_buffer_) SDL_ReleaseGPUBuffer(device_, vertex_buffer_);

    SDL_GPUBufferCreateInfo bi{};
    bi.usage = SDL_GPU_BUFFERUSAGE_VERTEX;
    bi.size = bytes;
    vertex_buffer_ = SDL_CreateGPUBuffer(device_, &bi);

    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage = SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD;
    ti.size = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);
    void* dst = SDL_MapGPUTransferBuffer(device_, transfer, false);
    std::memcpy(dst, mesh.vertices.data(), bytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);

    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTransferBufferLocation src{transfer, 0};
    SDL_GPUBufferRegion region{vertex_buffer_, 0, bytes};
    SDL_UploadToGPUBuffer(copy, &src, &region, false);
    SDL_EndGPUCopyPass(copy);
    SDL_SubmitGPUCommandBuffer(cmd);
    SDL_ReleaseGPUTransferBuffer(device_, transfer);

    vertex_count_ = static_cast<Uint32>(mesh.vertices.size());
}

bool Diorama::create_post_pipeline(std::string& error) {
    SDL_GPUShaderCreateInfo vs{};
    vs.code = kPostVertSpv.data();
    vs.code_size = kPostVertSpv.size();
    vs.entrypoint = "main";
    vs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    vs.stage = SDL_GPU_SHADERSTAGE_VERTEX;
    SDL_GPUShader* vertex = SDL_CreateGPUShader(device_, &vs);

    SDL_GPUShaderCreateInfo fs{};
    fs.code = kPostFragSpv.data();
    fs.code_size = kPostFragSpv.size();
    fs.entrypoint = "main";
    fs.format = SDL_GPU_SHADERFORMAT_SPIRV;
    fs.stage = SDL_GPU_SHADERSTAGE_FRAGMENT;
    fs.num_samplers = 1;
    fs.num_uniform_buffers = 1;
    SDL_GPUShader* fragment = SDL_CreateGPUShader(device_, &fs);
    if (!vertex || !fragment) {
        error = std::format("post shader creation failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUColorTargetDescription colour{};
    colour.format = SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

    SDL_GPUGraphicsPipelineCreateInfo pi{};
    pi.vertex_shader = vertex;
    pi.fragment_shader = fragment;
    pi.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    pi.rasterizer_state.cull_mode = SDL_GPU_CULLMODE_NONE;
    pi.target_info.color_target_descriptions = &colour;
    pi.target_info.num_color_targets = 1;

    post_pipeline_ = SDL_CreateGPUGraphicsPipeline(device_, &pi);
    SDL_ReleaseGPUShader(device_, vertex);
    SDL_ReleaseGPUShader(device_, fragment);
    if (!post_pipeline_) {
        error = std::format("post pipeline failed: {}", SDL_GetError());
        return false;
    }
    return true;
}

bool Diorama::render(const Camera& camera, const Look& look, const Grade& grade,
                     std::string& error) {
    if (vertex_count_ == 0) {
        error = "no geometry uploaded — refusing to present an empty frame as a render";
        return false;
    }

    const CameraBasis basis = camera_basis(camera);
    const float* right = basis.right;

    float view[16], proj[16];
    mat_look_at(basis, view);
    mat_perspective(camera.fov_degrees, static_cast<float>(width_) / static_cast<float>(height_),
                    0.1f, 100.0f, proj);

    Uniforms u{};
    mat_mul(proj, view, u.view_proj);
    // A high, slightly side-on key light: enough to separate top faces from walls.
    u.light_dir[0] = 0.40f;
    u.light_dir[1] = 0.80f;
    u.light_dir[2] = 0.45f;
    u.look[0] = look.directional;
    u.look[1] = look.fog;

    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    if (!cmd) {
        error = std::format("SDL_AcquireGPUCommandBuffer failed: {}", SDL_GetError());
        return false;
    }

    SDL_GPUColorTargetInfo colour{};
    colour.texture = grade.enabled ? scene_target_ : colour_target_;
    colour.clear_color = {0.10f, 0.11f, 0.16f, 1.0f};
    colour.load_op = SDL_GPU_LOADOP_CLEAR;
    colour.store_op = SDL_GPU_STOREOP_STORE;

    SDL_GPUDepthStencilTargetInfo depth{};
    depth.texture = depth_target_;
    depth.clear_depth = 1.0f;
    depth.load_op = SDL_GPU_LOADOP_CLEAR;
    depth.store_op = SDL_GPU_STOREOP_DONT_CARE;

    SDL_GPURenderPass* pass = SDL_BeginGPURenderPass(cmd, &colour, 1, &depth);
    SDL_BindGPUGraphicsPipeline(pass, pipeline_);
    SDL_GPUBufferBinding binding{vertex_buffer_, 0};
    SDL_BindGPUVertexBuffers(pass, 0, &binding, 1);
    if (tile_atlas_) {
        SDL_GPUTextureSamplerBinding tb{tile_atlas_, sampler_};
        SDL_BindGPUFragmentSamplers(pass, 0, &tb, 1);
    }
    PaletteBlock pb{};
    std::memcpy(pb.colour, palette_, sizeof(pb.colour));
    SDL_PushGPUFragmentUniformData(cmd, 0, &pb, sizeof(pb));
    SDL_PushGPUVertexUniformData(cmd, 0, &u, sizeof(u));
    SDL_DrawGPUPrimitives(pass, vertex_count_, 1, 0, 0);

    if (art_vertex_count_ > 0 && art_atlas_ && art_pipeline_) {
        SDL_BindGPUGraphicsPipeline(pass, art_pipeline_);
        SDL_GPUBufferBinding ab{art_buffer_, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &ab, 1);
        SDL_GPUTextureSamplerBinding atb{art_atlas_, sampler_};
        SDL_BindGPUFragmentSamplers(pass, 0, &atb, 1);
        SDL_PushGPUFragmentUniformData(cmd, 0, &u.look, sizeof(u.look));
        SDL_PushGPUVertexUniformData(cmd, 0, &u, sizeof(u));
        SDL_DrawGPUPrimitives(pass, art_vertex_count_, 1, 0, 0);
    }

    if (model_vertex_count_ > 0 && model_pipeline_) {
        SDL_BindGPUGraphicsPipeline(pass, model_pipeline_);
        SDL_GPUBufferBinding mb{model_buffer_, 0};
        SDL_BindGPUVertexBuffers(pass, 0, &mb, 1);
        SDL_PushGPUVertexUniformData(cmd, 0, &u, sizeof(u));
        SDL_DrawGPUPrimitives(pass, model_vertex_count_, 1, 0, 0);
    }

    if (sprite_vertex_count_ > 0 && sprite_atlas_) {
        SpriteUniforms su{};
        std::memcpy(su.view_proj, u.view_proj, sizeof(su.view_proj));
        su.camera_right[0] = right[0];
        su.camera_right[1] = right[1];
        su.camera_right[2] = right[2];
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
        out.texture = colour_target_;
        out.load_op = SDL_GPU_LOADOP_DONT_CARE;
        out.store_op = SDL_GPU_STOREOP_STORE;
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
    SDL_SubmitGPUCommandBuffer(cmd);

    return read_back(error);
}

bool Diorama::read_back(std::string& error) {
    const Uint32 bytes = static_cast<Uint32>(width_) * height_ * 4;
    SDL_GPUTransferBufferCreateInfo ti{};
    ti.usage = SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD;
    ti.size = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &ti);

    SDL_GPUCommandBuffer* cmd = SDL_AcquireGPUCommandBuffer(device_);
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(cmd);
    SDL_GPUTextureRegion region{};
    region.texture = colour_target_;
    region.w = static_cast<Uint32>(width_);
    region.h = static_cast<Uint32>(height_);
    region.d = 1;
    SDL_GPUTextureTransferInfo dst{};
    dst.transfer_buffer = transfer;
    SDL_DownloadFromGPUTexture(copy, &region, &dst);
    SDL_EndGPUCopyPass(copy);

    SDL_GPUFence* fence = SDL_SubmitGPUCommandBufferAndAcquireFence(cmd);
    SDL_WaitForGPUFences(device_, true, &fence, 1);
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

}  // namespace ffa::render
