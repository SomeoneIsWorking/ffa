#include "render/camera_rig.h"

#include <algorithm>
#include <cmath>

#include "game/facing.h"
#include "lucent/log.h"
#include "world/diorama_mesh.h"

namespace ffa::render {
namespace {

// Shortest way round, so turning from 350 to 10 degrees goes forward through zero rather than the
// long way about. remainderf keeps the authored camera bank in the canonical range.
float wrap180(float degrees) { return std::remainderf(degrees, 360.0f); }

// Exponential smoothing with a time constant, framerate-independent. dt <= 0 snaps: a headless
// single-frame render has no previous frame to move from, and pretending otherwise would put the
// camera somewhere between two poses that were never both real.
float approach(float from, float to, float dt, float tau) {
    if (dt <= 0.0f || tau <= 0.0f) return to;
    const float k = 1.0f - std::exp(-dt / tau);
    return from + (to - from) * k;
}

float approach_angle(float from, float to, float dt, float tau) {
    return wrap180(from + approach(0.0f, wrap180(to - from), dt, tau));
}

} // namespace

const char* mode_name(CameraMode mode) {
    switch (mode) {
    case CameraMode::kRoom: return "room";
    case CameraMode::kFollow: return "follow";
    case CameraMode::kFirst: return "first-person";
    }
    return "?";
}

bool parse_camera_mode(const std::string& text, CameraMode& out) {
    if (text == "room") {
        out = CameraMode::kRoom;
        return true;
    }
    if (text == "follow") {
        out = CameraMode::kFollow;
        return true;
    }
    if (text == "first") {
        out = CameraMode::kFirst;
        return true;
    }
    return false;
}

bool yaw_for_facing(std::uint8_t facing, float& yaw_degrees) {
    // The facing byte can in principle hold more than one bit; a diagonal is not a direction this
    // can name, so it is refused rather than averaged into something the game never meant.
    switch (facing & 0x0F) {
    case game::kNorth: yaw_degrees = 0.0f; return true;   // -z
    case game::kSouth: yaw_degrees = 180.0f; return true; // +z, toward the room camera
    case game::kEast: yaw_degrees = -90.0f; return true;  // +x
    case game::kWest: yaw_degrees = 90.0f; return true;   // -x
    default: return false;
    }
}

void CameraRig::set_mode(CameraMode mode) {
    if (mode == mode_) return;
    mode_ = mode;
    // A mode change is a cut. Smoothing across it would sweep the camera through the room's
    // geometry, which reads as a bug rather than as a transition.
    have_smoothed_ = false;
    lucent::info("render", "camera: {} (yaw {:+.0f} pitch {:+.0f} distance {:+.1f})", mode_name(mode_), yaw_,
                 pitch_offset_, distance_offset_);
}

CameraMode CameraRig::cycle_mode() {
    switch (mode_) {
    case CameraMode::kRoom: set_mode(CameraMode::kFollow); break;
    case CameraMode::kFollow: set_mode(CameraMode::kFirst); break;
    case CameraMode::kFirst: set_mode(CameraMode::kRoom); break;
    }
    return mode_;
}

void CameraRig::nudge(float d_yaw, float d_pitch, float d_distance) {
    set_adjustment(yaw_ + d_yaw, pitch_offset_ + d_pitch, distance_offset_ + d_distance);
}

void CameraRig::set_adjustment(float yaw, float pitch, float distance) {
    yaw_ = wrap180(yaw);
    // Clamped to poses that still have a horizon: past vertical the look-at basis degenerates and
    // the picture flips.
    pitch_offset_    = std::clamp(pitch, -80.0f, 80.0f);
    distance_offset_ = std::clamp(distance, -12.0f, 24.0f);
}

void CameraRig::reset() {
    yaw_             = 0.0f;
    pitch_offset_    = 0.0f;
    distance_offset_ = 0.0f;
    have_smoothed_   = false;
}

Camera CameraRig::solve(const RigInput& in, float dt) {
    // Rooms now coexist in one map-space scene. Resetting here would preserve the old screen cut
    // even though the geometry is continuous; only a map change names a different coordinate space.
    if (in.map_key != last_map_) {
        have_smoothed_ = false;
        last_map_      = in.map_key;
    }

    CameraMode mode = mode_;
    fell_back_      = false;
    if (mode != CameraMode::kRoom && !in.have_player) {
        // Said once per solve at warn level, with what was missing: a follow camera with nothing to
        // follow is otherwise indistinguishable from a follow camera that is working.
        lucent::warn("render",
                     "camera mode {} needs the player and there is no player billboard this frame "
                     "— framing the room instead",
                     mode_name(mode_));
        mode       = CameraMode::kRoom;
        fell_back_ = true;
    }

    Camera cam{};
    cam.fov_degrees = framing_.room_fov;

    if (mode == CameraMode::kRoom) {
        const float tx    = in.have_player ? in.player_x : in.room_center_x;
        const float ty    = in.have_player ? in.player_y : in.room_center_y;
        const float tz    = in.have_player ? in.player_z : in.room_center_z;
        sx_               = approach(have_smoothed_ ? sx_ : tx, tx, dt, framing_.smoothing);
        sy_               = approach(have_smoothed_ ? sy_ : ty, ty, dt, framing_.smoothing);
        sz_               = approach(have_smoothed_ ? sz_ : tz, tz, dt, framing_.smoothing);
        syaw_             = approach_angle(have_smoothed_ ? syaw_ : yaw_, yaw_, dt, framing_.smoothing);
        have_smoothed_    = true;
        cam.pitch_degrees = std::clamp(framing_.room_pitch + pitch_offset_, 2.0f, 89.0f);
        cam.distance      = std::max(1.0f, framing_.room_distance + distance_offset_);
        cam.yaw_degrees   = syaw_;
        cam.target_x      = sx_;
        cam.target_y      = sy_;
        cam.target_z      = sz_;
        return cam;
    }

    if (!have_smoothed_) {
        sx_            = in.player_x;
        sy_            = in.player_y;
        sz_            = in.player_z;
        syaw_          = (mode == CameraMode::kFirst && in.facing_known) ? wrap180(in.facing_yaw + yaw_) : yaw_;
        have_smoothed_ = true;
    } else {
        sx_              = approach(sx_, in.player_x, dt, framing_.smoothing);
        sy_              = approach(sy_, in.player_y, dt, framing_.smoothing);
        sz_              = approach(sz_, in.player_z, dt, framing_.smoothing);
        const float want = (mode == CameraMode::kFirst && in.facing_known) ? wrap180(in.facing_yaw + yaw_) : yaw_;
        syaw_            = approach_angle(syaw_, want, dt, framing_.smoothing);
    }

    cam.yaw_degrees = syaw_;
    cam.target_x    = sx_;
    cam.target_z    = sz_;

    if (mode == CameraMode::kFollow) {
        cam.pitch_degrees = std::clamp(framing_.follow_pitch + pitch_offset_, 2.0f, 89.0f);
        cam.distance      = std::max(1.0f, framing_.follow_distance + distance_offset_);
        cam.fov_degrees   = framing_.follow_fov;
        // Look at the character's middle rather than at its feet, so it sits in the frame instead
        // of hugging the bottom edge.
        cam.target_y = sy_ + framing_.eye_height * 0.5f;
    } else {
        // First person: the eye IS the target, and the renderer looks along the pose's own
        // direction instead of at a point. Level by default — the pitch keys tilt from there.
        cam.pitch_degrees = pitch_offset_;
        cam.distance      = 0.0f;
        cam.fov_degrees   = framing_.first_fov;
        cam.target_y      = sy_ + framing_.eye_height;
    }
    return cam;
}

} // namespace ffa::render
