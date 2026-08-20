// The HD-2D diorama renderer.
//
// Draws a room as real 3D geometry through SDL_GPU. Deliberately offscreen-capable: it renders to a
// texture and can hand back the pixels, so a diorama frame can be checked in a headless run the
// same way every other part of this port is checked, instead of only being looked at.
#pragma once

#include <cstdint>
#include <span>
#include <string>
#include <string_view>
#include <vector>

#include "world/diorama_mesh.h"

struct SDL_GPUCommandBuffer;
struct SDL_GPUDevice;
struct SDL_GPUGraphicsPipeline;
struct SDL_GPUBuffer;
struct SDL_GPUTexture;
struct SDL_GPUSampler;
struct SDL_Window;

namespace ffa::render {

// The tile atlases hold BOTH VRAM banks — 256 tiles each, bank 1 stacked under bank 0 — because on a
// CGB the tilemap's attribute byte picks the bank per tile, and reading only bank 0 draws the wrong
// artwork wherever the game used bank 1. 16 tiles across, 32 down: 256 slots per bank.
inline constexpr int kBgAtlasW = 128;
inline constexpr int kBgAtlasH = 256;

// Everything the renderer adds on top of the game's own pixels, as named scalars so a frame can be
// reproduced and each one tuned on its own. All of them start at zero: effects hide defects, so the
// raw geometry has to be right before any of this goes back on. `--fx` switches them.
struct Look {
    float ambient_occlusion = 0.0f;  // corner darkening baked into the mesh, 0..1
    float directional       = 0.0f;  // how much the key light shapes faces, 0..1
    float fog               = 0.0f;  // aerial perspective toward the far side, 0..1
    bool contact_shadows    = false; // an ellipse on the floor under each character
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

// A camera POSE, and nothing else: it knows where it is and what it looks at, and nothing about the
// game. Turning live state into one of these is render/camera_rig.h's job.
//
// The eye sits on an orbit about the target:
//
//     eye = target + distance * (cos(pitch)*sin(yaw), sin(pitch), cos(pitch)*cos(yaw))
//
// so yaw 0 puts the camera on +z looking north, and yaw increases counter-clockwise seen from
// above. `distance` 0 is the degenerate case ON PURPOSE — it is first person: the eye is the
// target, and the same yaw/pitch then say which way it looks rather than where it stands.
struct Camera {
    // An HD-2D camera: high, tilted down, looking at the middle of the room. Not a top-down view —
    // the tilt is what makes authored geometry read as a diorama.
    float pitch_degrees = 52.0f;
    float yaw_degrees   = 0.0f;
    // Framed so a whole 10x8 room fits with margin: at this pitch the room is foreshortened, so the
    // distance is set from the room's diagonal rather than its width.
    float distance    = 15.4f;
    float fov_degrees = 40.0f;
    float target_x    = world::kRoomW * 0.5f;
    float target_y    = 0.0f;
    float target_z    = world::kRoomH * 0.5f;

    bool first_person() const { return distance < 0.001f; }
};

// The pose resolved into vectors: where the eye is, which way it looks, and the horizontal right
// the billboards turn about. Exposed because it is the part of the renderer that can be wrong in a
// way a picture hides — a basis that has gone NaN draws an empty frame, which looks exactly like a
// camera pointed at nothing — and because a GPU is not needed to check it.
struct CameraBasis {
    float eye[3];
    float forward[3]; // unit, from the eye toward what it is looking at
    float right[3];   // unit, horizontal
    float up[3];      // the up used for the view matrix; not (0,1,0) when looking straight down
};

CameraBasis camera_basis(const Camera& camera);

class Diorama {
  public:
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
    static constexpr std::uint64_t kFenceTimeoutMs = 2000;

    // `window` may be null for a headless render. Returns false with `error` filled.
    bool init(SDL_Window* window, int width, int height, std::string& error);

    // `index_atlas` is a 128x256 R8 image of the guest's BG tiles storing a colour INDEX 0-3 per
    // pixel; `palette_rgb` is 32 RGB triples (8 palettes x 4), GBC-corrected.
    void set_mesh(const world::RoomMesh& mesh, std::span<const std::uint8_t> index_atlas,
                  std::span<const float> palette_rgb);

    // Characters. `index_atlas` is a 128x256 R8 image of the guest's OBJ tiles across both VRAM
    // banks, storing a colour INDEX 0-3 per pixel; `obj_palette_rgb` is 32 GBC-corrected RGB
    // triples (8 OBJ palettes x 4). Index 0 is transparent, as on the hardware.
    // Uploads the hand-designed artwork atlas and the quads that use it. An empty atlas or an

    void set_sprites(const world::SpriteBatch& batch, std::span<const std::uint8_t> index_atlas,
                     std::span<const float> obj_palette_rgb);

    // Hand-woven voxel models. An empty stream leaves the pass switched off rather than drawing
    // nothing through it.
    void set_models(const world::RoomMesh& mesh);

    // Renders one frame. With a window, presents to it; otherwise renders offscreen.
    bool render(const Camera& camera, std::string& error) { return render(camera, Look{}, Grade{}, error); }
    bool render(const Camera& camera, const Look& look, const Grade& grade, std::string& error);

    // The last rendered frame as RGBA8888, for headless verification. Empty if nothing was drawn.
    std::span<const std::uint32_t> pixels() const { return readback_; }

    int width() const { return width_; }
    int height() const { return height_; }

  private:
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

    SDL_GPUDevice* device_                    = nullptr;
    SDL_Window* window_                       = nullptr;
    SDL_GPUGraphicsPipeline* pipeline_        = nullptr;
    SDL_GPUBuffer* vertex_buffer_             = nullptr;
    SDL_GPUGraphicsPipeline* sprite_pipeline_ = nullptr;
    SDL_GPUBuffer* sprite_buffer_             = nullptr;
    SDL_GPUTexture* sprite_atlas_             = nullptr;
    SDL_GPUTexture* tile_atlas_               = nullptr;
    float palette_[32 * 4]{};
    float obj_palette_[32 * 4]{};
    SDL_GPUSampler* sampler_           = nullptr;
    SDL_GPUSampler* sampler_linear_    = nullptr; // for the post pass, which must interpolate
    std::uint32_t sprite_vertex_count_ = 0;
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
    int width_ = 0, height_ = 0;
    std::uint32_t vertex_count_ = 0;
    std::vector<std::uint32_t> readback_;
};

} // namespace ffa::render
