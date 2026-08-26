// Where the camera is, and what it is looking at.
//
// The diorama renderer takes a Camera as a pose and knows nothing about the game. This is the piece
// that turns live state into that pose: which mode is active, where the player is, and how the
// pose moves between one frame and the next.
//
// Three modes, after gen1recomp's voxel mod, which offers the same three:
//
//   room    the whole room framed from a high corner. With a live player, its target follows the
//           terrain-projected player anchor; without one, it retains the historical room centre.
//   follow  the camera tracks the player at a lower, closer pose. Its yaw does NOT follow the
//           player's facing: in a game where you change direction every few steps, a camera that
//           swings with you is unusable. Yaw is the viewer's, moved with the camera keys.
//   first   the camera IS the player, looking the way the player looks.
//
// WHAT IS MEASURED AND WHAT IS CHOSEN. The player's X/Z comes from the game and Y from the terrain
// projection at those feet. All three are the world anchor of the player's own semantic billboard,
// so the camera consumes the same position the character is drawn at rather than a second conversion
// that could disagree with it. The facing comes from the entity's facing byte. Everything else here
// — eye height, distances, how fast the camera catches up — is chosen framing, and is named so it can
// be tuned rather than discovered in the code.
//
// A rig with no player does NOT quietly point at the origin: it says so and falls back to the room
// framing, because a first-person camera at (0,0) looks like a rendering bug rather than a missing
// input.
#pragma once

#include <cstdint>
#include <string>

#include "render/camera_view.h"

namespace ffa::render {

enum class CameraMode : std::uint8_t { kRoom, kFollow, kFirst };

const char* mode_name(CameraMode mode);
// Parses `room`, `follow` or `first`. Returns false for anything else rather than defaulting.
bool parse_camera_mode(const std::string& text, CameraMode& out);

// What the rig needs from the running game, with absence spelled out rather than encoded as zero.
struct RigInput {
    bool have_player    = false;
    float player_x      = 0.0f; // world units, the player's feet
    float player_y      = 0.0f;
    float player_z      = 0.0f;
    bool facing_known   = false;
    float facing_yaw    = 0.0f; // degrees; see yaw_for_facing()
    float room_center_x = world::kRoomW * 0.5f;
    float room_center_y = 0.0f;
    float room_center_z = world::kRoomH * 0.5f;
    // A room transition is ordinary movement in the connected map. Only changing maps is a real
    // discontinuity that resets smoothing.
    int map_key = -1;
};

// The player's facing byte (game::Facing bits) as a camera yaw. North is 0 and yaw increases
// counter-clockwise seen from above, matching the eye placement in Diorama::render.
// Returns false when the byte names no single direction, so the caller keeps the yaw it had rather
// than snapping to north.
bool yaw_for_facing(std::uint8_t facing, float& yaw_degrees);

class CameraRig {
  public:
    // The framing constants, all named. With no player, or with a player on level zero, the room
    // pose is exactly the renderer's historical default.
    struct Framing {
        float room_pitch = 52.0f, room_distance = 15.4f, room_fov = 40.0f;
        float follow_pitch = 38.0f, follow_distance = 6.0f, follow_fov = 45.0f;
        // The character is one cell tall, so the eye sits just under the top of the sprite.
        float eye_height = 0.72f;
        float first_fov  = 62.0f;
        // Seconds for the camera to close most of the gap to where it should be. Zero is a rigid
        // camera that jitters with every pixel the player moves; too long and it lags behind.
        float smoothing = 0.10f;
    };

    void set_mode(CameraMode mode);
    CameraMode mode() const { return mode_; }
    // room -> follow -> first -> room.
    CameraMode cycle_mode();

    // Viewer adjustments, in degrees / world units. Pitch and distance are clamped to poses the
    // renderer can actually draw; yaw wraps.
    void nudge(float d_yaw, float d_pitch, float d_distance);
    // Absolute form used by live UI controls. It has the same clamps as nudge and resets no
    // smoothing state, so dragging a slider remains continuous rather than becoming a camera cut.
    void set_adjustment(float yaw, float pitch, float distance);
    void reset();

    // `dt` is the seconds since the last solve; 0 means snap (a headless single-frame render, or
    // the first frame after a mode change).
    Camera solve(const RigInput& in, float dt);

    Framing& framing() { return framing_; }
    const Framing& framing() const { return framing_; }

    // True when the last solve wanted the player and did not have one, so the caller can report a
    // fallback rather than a picture that is merely odd.
    bool fell_back() const { return fell_back_; }
    // The yaw the last solve used, for the caller that must hide the player's own billboard.
    float yaw() const { return yaw_; }

  private:
    Framing framing_{};
    CameraMode mode_       = CameraMode::kRoom;
    float yaw_             = 0.0f; // viewer's yaw offset in room/follow, absolute in first person
    float pitch_offset_    = 0.0f;
    float distance_offset_ = 0.0f;
    // Smoothed state.
    bool have_smoothed_ = false;
    float sx_ = 0.0f, sy_ = 0.0f, sz_ = 0.0f, syaw_ = 0.0f;
    int last_map_   = -1;
    bool fell_back_ = false;
};

} // namespace ffa::render
