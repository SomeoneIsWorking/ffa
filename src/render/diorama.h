// The HD-2D diorama renderer.
//
// Draws a room as real 3D geometry through SDL_GPU. Deliberately offscreen-capable: it renders to a
// texture and can hand back the pixels, so a diorama frame can be checked in a headless run the
// same way every other part of this port is checked, instead of only being looked at.
#pragma once

#include <array>
#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <string_view>
#include <vector>

#include "render/camera_view.h"
#include "render/gpu_readback.h"
#include "render/shadow_map.h"
#include "render/sprite_gpu_cache.h"
#include "world/diorama_mesh.h"

struct SDL_GPUCommandBuffer;
struct SDL_GPUDevice;
struct SDL_GPUGraphicsPipeline;
struct SDL_GPUBuffer;
struct SDL_GPUTexture;
struct SDL_GPUSampler;
struct SDL_Window;

namespace ffa::render {

// The GPU atlas contract has 512 slots: 16 tiles across and 32 down. Native room backgrounds use
// the executed image's proved bank-0 artwork and leave the lower half empty; native OBJ provenance
// can address both 256-slot banks. The dimensions are a renderer contract, not a guest-VRAM input.
inline constexpr int kBgAtlasW = SpriteGpuCache::kAtlasWidth;
inline constexpr int kBgAtlasH = SpriteGpuCache::kAtlasHeight;

// Everything the renderer adds on top of the game's own pixels, as named scalars so a frame can be
// reproduced and each one tuned on its own. These are the restrained shipping defaults; `--fx none`
// selects the raw geometry view used to expose defects.
struct Look {
    float ambient_occlusion = 0.28f; // corner darkening baked into the mesh, 0..1
    float directional       = 0.78f; // how much the key light shapes faces, 0..1
    float fog               = 0.12f; // aerial perspective toward the far side, 0..1
    bool contact_shadows    = true;  // an ellipse on the floor under each character
    float cast_shadows      = 0.72f; // directional depth-map strength, 0..1
};

// The HD-2D grade. Off by default in no sense — it is what the look IS — but every knob is named
// so a frame can be reproduced, and `enabled` turns the whole pass off for verification against
// the raw render.
struct Grade {
    bool enabled = false; // off until the geometry itself is right — effects hide defects
    // Retuned once the artwork carried its own contrast. The first set of numbers was chosen
    // against flat palette-coloured boxes, where heavy bloom and a wide defocus band added the
    // depth the geometry lacked; over hand-drawn stone the same numbers only washed it out.
    float focus_centre    = 0.54f; // screen Y the diorama is sharp at, 0 top .. 1 bottom
    float focus_half      = 0.32f; // half-height of the in-focus band
    float blur_radius     = 1.7f;  // pixels, at full defocus
    float bloom           = 0.09f; // a lift on the brightest stone, not a glow over everything
    float bloom_threshold = 0.84f;
    float vignette        = 0.30f;
};

// One independently coloured room in map space. Rooms on the same map share tile graphics but
// can select different DX palette blocks, so a connected world cannot be flattened into the old
// single-palette draw without recolouring its neighbors.
struct WorldChunk {
    std::shared_ptr<const world::RoomMesh> mesh;
    std::vector<std::uint8_t> tile_atlas;
    std::vector<float> palette_rgb;
    float origin_x = 0.0f;
    float origin_z = 0.0f;
};

class Diorama {
  public:
    using ReadbackMode = GpuReadback::Mode;

    using SpriteUploadStats = SpriteGpuCache::Stats;

    ~Diorama();

    // ── the device-loss latch ──────────────────────────────────────────────────────────────────
    //
    // A GPU fault is NOT a per-frame error you retry. The hang belongs to the whole card, the
    // kernel resets it, and the process that loses that fight is the one drawing the desktop. The
    // damage from a bad render path is never the first fault — it is the fifteen submits after it,
    // fired into a card that is mid-reset because the frame loop treated an empty frame as a
    // hiccup and came round again.
    //
    // So the latch is PROCESS-WIDE and one-way. The first failed acquire, failed submit, or fence
    // wait that outlasts its deadline sets it; after that every entry point below returns without
    // touching the device, and the caller's loop is expected to END rather than draw again. It is
    // static because the fault is a property of the card, not of one Diorama: a second renderer
    // constructed after the first died would otherwise happily start submitting again.
    static bool device_lost() { return lost_; }
    static const std::string& device_lost_reason() { return lost_reason_; }
    // Records the first fault and logs it once. Public so the offscreen and windowed drivers can
    // latch on a failure they detect outside this class.
    static void latch_device_lost(std::string_view where);
    // Tests only: the latch is one-way by design, and this is the door that lets a self-test prove
    // it FIRES. Nothing in the app calls it.
    static void reset_device_lost_for_test() {
        lost_ = false;
        lost_reason_.clear();
    }

    // How long a readback may wait for its fence before the wait is called a hang. Generous for a
    // real frame, far short of the "process held open through a GPU reset" case an unbounded
    // SDL_WaitForGPUFences produces.
    static constexpr std::uint64_t kFenceTimeoutMs = GpuReadback::kFenceTimeoutMs;

    // `window` may be null for a headless render. Returns false with `error` filled.
    bool init(SDL_Window* window, int width, int height, std::string& error,
              ReadbackMode readback_mode = ReadbackMode::kBlocking);

    // `index_atlas` is a 128x256 R8 image of the guest's BG tiles storing a colour INDEX 0-3 per
    // pixel; `palette_rgb` is 32 RGB triples (8 palettes x 4), GBC-corrected.
    void set_mesh(const world::RoomMesh& mesh, std::span<const std::uint8_t> index_atlas,
                  std::span<const float> palette_rgb);

    // Replaces the terrain with independently textured/paletted chunks in one map coordinate
    // system. Origins are applied during upload, leaving the authored room meshes reusable.
    void set_world(std::span<const WorldChunk> chunks);

    // Updates only one already-streamed room's animated pixels and palette. Meshes, neighboring
    // chunks, model buffers, and shadow geometry keep their immutable lifetime.
    void update_world_chunk_visuals(float origin_x, float origin_z, std::span<const std::uint8_t> index_atlas,
                                    std::span<const float> palette_rgb);

    // Characters. `index_atlas` is a 128x256 R8 image of the native OBJ tiles across both banks,
    // storing a colour INDEX 0-3 per pixel. The palette presentation includes the original LCD's
    // ordered scanline transitions; `atlas_revision` changes exactly when the pixels change, so
    // stable animation frames update only the vertex stream. Index 0 is transparent, as on hardware.
    void set_sprites(const world::SpriteBatch& batch, std::span<const std::uint8_t> index_atlas,
                     std::uint64_t atlas_revision, const SpritePalettePresentation& palette);

    const SpriteUploadStats& sprite_upload_stats() const { return sprite_gpu_.stats(); }

    // Hand-woven voxel models. An empty stream leaves the pass switched off rather than drawing
    // nothing through it.
    void set_models(const world::RoomMesh& mesh);

    // Renders one frame. The output remains offscreen: blocking mode makes that exact frame
    // immediately available to verification, while pipelined mode returns the newest completed
    // frame without stalling live play on a GPU fence.
    bool render(const Camera& camera, std::string& error) { return render(camera, Look{}, Grade{}, error); }
    bool render(const Camera& camera, const Look& look, const Grade& grade, std::string& error);

    // The last rendered frame as RGBA8888, for headless verification. Empty if nothing was drawn.
    std::span<const std::uint32_t> pixels() const { return readback_.pixels(); }

    int width() const { return width_; }
    int height() const { return height_; }

  private:
    struct TerrainGpu {
        SDL_GPUBuffer* vertices = nullptr;
        SDL_GPUTexture* atlas   = nullptr;
        std::array<float, 32 * 4> palette{};
        std::vector<std::uint8_t> atlas_pixels;
        float origin_x             = 0.0f;
        float origin_z             = 0.0f;
        std::uint32_t vertex_count = 0;
    };

    // Submits `cmd` and latches the device lost if it fails. Returns false when it did.
    bool submit(SDL_GPUCommandBuffer* cmd, const char* where);
    // Acquires a command buffer, latching on failure. Null means "do not proceed".
    SDL_GPUCommandBuffer* acquire(const char* where);

    static bool lost_;
    static std::string lost_reason_;

    bool create_pipeline(std::string& error);
    bool create_sprite_pipeline(std::string& error);
    bool create_model_pipeline(std::string& error);
    bool create_post_pipeline(std::string& error);
    bool read_back(std::string& error);
    void set_model_vertices(std::span<const world::ModelVertex> vertices);

    SDL_GPUDevice* device_                    = nullptr;
    SDL_Window* window_                       = nullptr;
    SDL_GPUGraphicsPipeline* pipeline_        = nullptr;
    SDL_GPUGraphicsPipeline* sprite_pipeline_ = nullptr;
    SpriteGpuCache sprite_gpu_;
    SDL_GPUSampler* sampler_        = nullptr;
    SDL_GPUSampler* sampler_linear_ = nullptr; // for the post pass, which must interpolate
    // Hand-designed artwork: a full-colour RGBA atlas and its own pass. Separate from the tile
    // atlas because that one holds colour INDICES for the game's palettes, and the whole point of
    // authored artwork is that it carries its own colour.
    // Hand-woven .vox models: their own pass, because they need no texture at all — the colour is
    // in the vertices, straight out of the file's palette.
    SDL_GPUGraphicsPipeline* model_pipeline_ = nullptr;
    SDL_GPUBuffer* model_buffer_             = nullptr;
    std::uint32_t model_vertex_count_        = 0;
    SDL_GPUGraphicsPipeline* post_pipeline_  = nullptr;
    SDL_GPUTexture* scene_target_            = nullptr;
    SDL_GPUTexture* colour_target_           = nullptr;
    SDL_GPUTexture* depth_target_            = nullptr;
    ShadowMap shadow_map_;
    GpuReadback readback_;
    std::vector<TerrainGpu> terrain_;
    int width_ = 0, height_ = 0;
};

} // namespace ffa::render
