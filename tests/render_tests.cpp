// Render tests: the camera. Not the pictures — those are checked by rendering them — but the two
// pieces that decide where the camera is, and that fail SILENTLY when they are wrong.
//
// A camera basis that has gone NaN draws an empty frame, and an empty frame looks exactly like a
// camera correctly pointed at an empty room. A rig that quietly falls back to the room framing
// looks exactly like a rig whose follow mode was never switched on. Both are checked here rather
// than by looking at a render, because looking at a render is how they were missed.

#include <cmath>
#include <print>
#include <string>

#include "game/state.h"
#include "render/camera_rig.h"
#include "render/diorama.h"
#include "render/lighting.h"

namespace {
int g_checks = 0, g_failures = 0;
void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) {
        ++g_failures;
        std::println("FAIL  {}", what);
    }
}
bool near(float a, float b, float eps = 0.001f) { return std::abs(a - b) < eps; }
bool finite3(const float v[3]) { return std::isfinite(v[0]) && std::isfinite(v[1]) && std::isfinite(v[2]); }
} // namespace

int main() {
    using namespace ffa::render;

    // ── the basis ───────────────────────────────────────────────────────────────────────────────
    // Yaw 0 is where the room camera has always been: on +z, looking north, with +x to the right.
    {
        Camera c{};
        c.pitch_degrees     = 0.0f;
        c.distance          = 10.0f;
        c.target_x          = 0.0f;
        c.target_y          = 0.0f;
        c.target_z          = 0.0f;
        const CameraBasis b = camera_basis(c);
        check(near(b.eye[0], 0.0f) && near(b.eye[1], 0.0f) && near(b.eye[2], 10.0f), "yaw 0 puts the eye on +z");
        check(near(b.forward[2], -1.0f), "yaw 0 looks north (-z)");
        check(near(b.right[0], 1.0f) && near(b.right[2], 0.0f), "yaw 0 has +x to the right");
        check(near(b.up[1], 1.0f), "a level camera has +y up");
    }

    // Yaw -90 is what the player facing EAST resolves to, and it must look along +x. This is the
    // link between a game-side facing byte and a direction in the world; getting the sign wrong
    // gives a first-person camera that looks behind the player, which reads as the sprite being
    // mirrored rather than as the camera being backwards.
    {
        float yaw = 0.0f;
        check(yaw_for_facing(ffa::game::kEast, yaw) && near(yaw, -90.0f), "facing east is yaw -90");
        Camera c{};
        c.pitch_degrees     = 0.0f;
        c.distance          = 0.0f;
        c.yaw_degrees       = yaw;
        const CameraBasis b = camera_basis(c);
        check(near(b.forward[0], 1.0f, 0.01f), "yaw -90 looks along +x");
        check(near(b.right[2], 1.0f, 0.01f), "looking east, +z is to the right");
    }

    check(
        [] {
            float y;
            return yaw_for_facing(ffa::game::kNorth, y) && near(y, 0.0f);
        }(),
        "facing north is yaw 0");
    check(
        [] {
            float y;
            return yaw_for_facing(ffa::game::kSouth, y) && near(y, 180.0f);
        }(),
        "facing south is yaw 180");
    check(
        [] {
            float y;
            return yaw_for_facing(ffa::game::kWest, y) && near(y, 90.0f);
        }(),
        "facing west is yaw 90");
    // Refused, not averaged: two bits name no direction this can turn into an angle.
    check(
        [] {
            float y = 7.0f;
            return !yaw_for_facing(ffa::game::kNorth | ffa::game::kEast, y) && near(y, 7.0f);
        }(),
        "a facing byte with two directions is REFUSED and leaves the yaw alone");
    check(
        [] {
            float y = 7.0f;
            return !yaw_for_facing(0x00, y);
        }(),
        "a facing byte with no direction is refused");

    // Straight down: the case that used to produce a blank frame. Every vector must still be
    // finite, and looking down the screen's up must be north.
    {
        Camera c{};
        c.pitch_degrees     = 90.0f;
        c.distance          = 20.0f;
        const CameraBasis b = camera_basis(c);
        check(finite3(b.eye) && finite3(b.forward) && finite3(b.right) && finite3(b.up),
              "a camera looking STRAIGHT DOWN has a finite basis (it used to be all NaN)");
        check(near(b.forward[1], -1.0f, 0.001f), "pitch 90 looks straight down");
        check(near(b.up[2], -1.0f, 0.01f), "looking down, north is up on screen");
    }

    // Character quads use this resolved up vector, not world +Y. At the shipping HD-2D pitch,
    // world +Y points partly into the camera and visibly squashes the character card into the
    // terrain; camera up is perpendicular to the view and preserves the sprite's screen height.
    {
        Camera c{};
        c.pitch_degrees         = 52.0f;
        c.yaw_degrees           = 35.0f;
        const CameraBasis b     = camera_basis(c);
        const float up_length   = std::sqrt(b.up[0] * b.up[0] + b.up[1] * b.up[1] + b.up[2] * b.up[2]);
        const float up_dot_view = b.up[0] * b.forward[0] + b.up[1] * b.forward[1] + b.up[2] * b.forward[2];
        check(near(up_length, 1.0f) && near(up_dot_view, 0.0f),
              "the sprite's camera-up axis is unit length and perpendicular to the view");
        check(b.up[1] > 0.0f && b.up[1] < 1.0f && std::abs(b.up[2]) > 0.1f,
              "a pitched sprite uses camera up rather than the foreshortened world +Y axis");
    }

    // First person is the same formula with distance 0, not a second one.
    {
        Camera c{};
        c.distance      = 0.0f;
        c.pitch_degrees = 0.0f;
        c.target_x      = 3.0f;
        c.target_y      = 0.7f;
        c.target_z      = 4.0f;
        check(c.first_person(), "distance 0 is first person");
        const CameraBasis b = camera_basis(c);
        check(near(b.eye[0], 3.0f) && near(b.eye[1], 0.7f) && near(b.eye[2], 4.0f),
              "at distance 0 the eye IS the target");
        check(finite3(b.forward) && near(b.forward[2], -1.0f), "and it still has a direction");
    }

    // ── the rig ─────────────────────────────────────────────────────────────────────────────────
    // Room mode must reproduce the framing every render before the rig existed used, or every
    // picture checked against the game's own frame silently stops being the same picture.
    {
        CameraRig rig;
        RigInput in;
        const Camera c = rig.solve(in, 0.0f);
        check(near(c.pitch_degrees, 52.0f) && near(c.distance, 15.4f) && near(c.fov_degrees, 40.0f),
              "the default rig is the historical room framing");
        check(near(c.target_x, 5.0f) && near(c.target_y, 0.0f) && near(c.target_z, 4.0f) && near(c.yaw_degrees, 0.0f),
              "and it frames the middle of the room from +z");
        check(!rig.fell_back(), "framing the room is not a fallback");
    }

    {
        CameraRig rig;
        RigInput in;
        in.room_center_y = 2.5f;
        const Camera c   = rig.solve(in, 0.0f);
        check(near(c.target_y, 2.5f), "room mode frames an elevated static geometry centre without a player");
    }

    // Room mode follows the semantic player anchor in all three axes. Keeping Y at level zero
    // buries the view in a cliff whenever the player stands on a raised terrace.
    {
        CameraRig rig;
        RigInput in;
        in.have_player          = true;
        in.player_x             = 2.0f;
        in.player_z             = 7.0f;
        const Camera level_zero = rig.solve(in, 0.0f);
        check(near(level_zero.target_y, 0.0f), "a level-zero player preserves the historical room target height");
        in.player_y    = 4.0f;
        const Camera c = rig.solve(in, 0.0f);
        check(near(c.target_x, 2.0f) && near(c.target_y, 4.0f) && near(c.target_z, 7.0f),
              "room framing targets an elevated player's complete world anchor");
        check(near(c.pitch_degrees, 52.0f) && near(c.distance, 15.4f) && near(c.fov_degrees, 40.0f),
              "elevation does not change the verified room framing");
    }

    // Follow with nothing to follow must SAY so and frame the room, not point at the origin.
    {
        CameraRig rig;
        rig.set_mode(CameraMode::kFollow);
        RigInput in; // have_player = false
        in.room_center_y = 2.5f;
        const Camera c   = rig.solve(in, 0.0f);
        check(rig.fell_back(), "follow with no player reports that it fell back");
        check(near(c.target_x, 5.0f) && near(c.target_y, 2.5f) && near(c.target_z, 4.0f),
              "and frames the room geometry rather than (0,0,0)");
    }

    // With a player it follows them, from a closer pose than the room camera.
    {
        CameraRig rig;
        rig.set_mode(CameraMode::kFollow);
        RigInput in;
        in.have_player          = true;
        in.player_x             = 2.0f;
        in.player_z             = 7.0f;
        const Camera level_zero = rig.solve(in, 0.0f);
        check(near(level_zero.target_y, rig.framing().eye_height * 0.5f),
              "a level-zero player preserves the historical follow target height");
        in.player_y    = 4.0f;
        const Camera c = rig.solve(in, 0.0f);
        check(!rig.fell_back(), "a player present is not a fallback");
        check(near(c.target_x, 2.0f) && near(c.target_y, 4.0f + rig.framing().eye_height * 0.5f) &&
                  near(c.target_z, 7.0f),
              "follow targets the elevated player's middle");
        check(c.distance > 0.0f && c.distance < 15.4f, "from closer than the room camera");
    }

    // First person sits at the player's eye and turns with their facing.
    {
        CameraRig rig;
        rig.set_mode(CameraMode::kFirst);
        RigInput in;
        in.have_player          = true;
        in.player_x             = 2.0f;
        in.player_z             = 7.0f;
        in.facing_known         = true;
        in.facing_yaw           = 90.0f; // west
        const Camera level_zero = rig.solve(in, 0.0f);
        check(near(level_zero.target_y, rig.framing().eye_height),
              "a level-zero player preserves the historical first-person eye height");
        in.player_y    = 4.0f;
        const Camera c = rig.solve(in, 0.0f);
        check(c.first_person(), "first person has no orbit distance");
        check(near(c.target_y, 4.0f + rig.framing().eye_height),
              "the eye is at head height above the elevated player, not level zero");
        check(near(c.yaw_degrees, 90.0f), "and looks the way the player faces");
    }

    // Smoothing: with a real dt the camera moves PART of the way. Crossing a room boundary on the
    // same map stays continuous; changing maps is the only coordinate-space cut.
    {
        CameraRig rig;
        rig.set_mode(CameraMode::kFollow);
        RigInput in;
        in.have_player = true;
        in.player_x    = 0.0f;
        in.player_z    = 0.0f;
        in.map_key     = 3;
        rig.solve(in, 0.0f);
        in.player_x        = 10.0f;
        in.player_y        = 4.0f;
        const Camera moved = rig.solve(in, 1.0f / 60.0f);
        check(moved.target_x > 0.0f && moved.target_x < 10.0f,
              "the camera moves part of the way toward the player in one frame");
        check(moved.target_y > rig.framing().eye_height * 0.5f &&
                  moved.target_y < 4.0f + rig.framing().eye_height * 0.5f,
              "the same smoothing follows terrain elevation instead of cutting vertically");

        in.player_x             = 11.0f;
        const Camera continuous = rig.solve(in, 1.0f / 60.0f);
        check(continuous.target_x > moved.target_x && continuous.target_x < 11.0f,
              "walking into another room stays continuous in map coordinates");

        in.map_key       = 4;
        const Camera cut = rig.solve(in, 1.0f / 60.0f);
        check(near(cut.target_x, 11.0f) && near(cut.target_y, 4.0f + rig.framing().eye_height * 0.5f),
              "changing maps resets horizontal and vertical smoothing because it changes coordinate space");
    }

    // Room mode uses its own smoothing branch; terrace steps must ease in Y just as map-space
    // movement eases in X/Z instead of cutting the view vertically.
    {
        CameraRig rig;
        RigInput in;
        in.have_player = true;
        in.map_key     = 3;
        rig.solve(in, 0.0f);
        in.player_y        = 4.0f;
        const Camera moved = rig.solve(in, 1.0f / 60.0f);
        check(moved.target_y > 0.0f && moved.target_y < 4.0f,
              "room framing smooths toward the player's new terrain elevation");
    }

    // Modes cycle, and the viewer's adjustments survive a mode change.
    {
        CameraRig rig;
        check(rig.cycle_mode() == CameraMode::kFollow, "room cycles to follow");
        check(rig.cycle_mode() == CameraMode::kFirst, "follow cycles to first person");
        check(rig.cycle_mode() == CameraMode::kRoom, "first person cycles back to room");
        rig.nudge(30.0f, 0.0f, 0.0f);
        check(near(rig.yaw(), 30.0f), "a yaw nudge is kept");
        rig.nudge(0.0f, 500.0f, 0.0f);
        RigInput in;
        check(rig.solve(in, 0.0f).pitch_degrees <= 89.0f, "pitch is clamped to a pose that still has a horizon");
        rig.reset();
        check(near(rig.yaw(), 0.0f), "reset returns the viewer's adjustments to zero");
    }

    CameraMode parsed = CameraMode::kRoom;
    check(parse_camera_mode("follow", parsed) && parsed == CameraMode::kFollow, "a mode name parses");
    check(!parse_camera_mode("overhead", parsed), "an unknown mode name is REFUSED, not defaulted");

    // The shipping light and shadow camera are one frame, so visible face shading and cast-shadow
    // direction cannot drift into two contradictory suns.
    {
        const Look look;
        check(look.directional > 0.0f && look.cast_shadows > 0.0f && look.contact_shadows,
              "the shipping view enables face light, cast shadows, and character grounding");
        Camera camera;
        const LightingFrame light = make_lighting_frame(camera, 16.0f / 9.0f);
        const float length =
            std::sqrt(light.direction[0] * light.direction[0] + light.direction[1] * light.direction[1] +
                      light.direction[2] * light.direction[2]);
        check(near(length, 1.0f) && light.direction[1] > 0.5f,
              "the shared directional light is normalized and comes from above");
        const CameraBasis view   = camera_basis(camera);
        const float screen_right = light.direction[0] * view.right[0] + light.direction[1] * view.right[1] +
                                   light.direction[2] * view.right[2];
        const float screen_up =
            light.direction[0] * view.up[0] + light.direction[1] * view.up[1] + light.direction[2] * view.up[2];
        check(screen_right < -0.25f && screen_up > 0.25f,
              "the shipping light comes from the top-left of the default view");
        check(light.direction[2] < -0.25f,
              "north light sends a north-facing cliff wall shadow south onto its lower ground");
        bool finite_matrix = true;
        for (float value : light.shadow_view_projection) finite_matrix = finite_matrix && std::isfinite(value);
        check(finite_matrix, "the shadow view-projection is finite for the shipping camera");
    }

    // ── native OBJ raster-palette uniform ─────────────────────────────────────────────────────
    // DX can replace all six actor palettes at any of 16 ordered LCDC-effect scanlines. The GPU
    // payload must retain every transition independently; a three-band model or a flattened final
    // palette would make the high-index checks below fail.
    {
        SpritePalettePresentation source;
        for (std::size_t i = 0; i < source.static_rgb.size(); ++i) source.static_rgb[i] = static_cast<float>(1000 + i);
        for (std::size_t i = 0; i < source.leading_rgb.size(); ++i)
            source.leading_rgb[i] = static_cast<float>(2000 + i);
        for (std::size_t transition = 0; transition < source.transitions.size(); ++transition) {
            source.transitions[transition].first_scanline = static_cast<std::uint8_t>(transition * 8);
            source.transitions[transition].last_scanline  = static_cast<std::uint8_t>(transition * 8 + 7);
            for (std::size_t i = 0; i < source.transitions[transition].rgb.size(); ++i)
                source.transitions[transition].rgb[i] = static_cast<float>(3000 + transition * 100 + i);
        }
        source.transition_count = 16;
        source.raster_active    = true;

        const SpritePaletteUniform uniform = build_sprite_palette_uniform(source);
        check(uniform.static_colours[24][0] == 1072.0f && uniform.static_colours[24][3] == 1.0f,
              "static palettes 6-7 remain independent four-component GPU colours");
        check(uniform.leading_colours[0][0] == 2000.0f && uniform.leading_colours[23][2] == 2071.0f,
              "all six leading raster palettes reach the GPU payload");
        check(uniform.transition_colours[0][0] == 3000.0f &&
                  uniform.transition_colours[15 * 24 + 5 * 4 + 3][2] == 4571.0f,
              "all 16 transitions retain independent values for every one of the six palettes");
        check(uniform.transition_ranges[0][0] == 0.0f && uniform.transition_ranges[15][1] == 127.0f &&
                  uniform.raster[0] == 1.0f && uniform.raster[1] == 16.0f,
              "the GPU payload carries ordered scanline boundaries and the exact transition count");
    }

    // ── the device-loss latch, against BOTH classes ───────────────────────────────────────────
    //
    // This one needs no GPU on purpose: the whole point of the latch is that after a fault the
    // renderer answers WITHOUT touching the device, so a null device is the honest fixture. Both
    // classes are run because a latch that reports "lost" unconditionally would pass a one-sided
    // test and would also switch the renderer off on a healthy card forever.
    {
        Diorama::reset_device_lost_for_test();
        Diorama d; // no init(): device_ is null, so any GPU call would crash if one were made
        std::string err;
        check(!Diorama::device_lost(), "a fresh process has NOT lost the device");
        const bool healthy_render = d.render(Camera{}, err);
        check(!healthy_render && err.find("no geometry") != std::string::npos,
              "with the latch clear, render fails for its own reason, not the latch's");

        Diorama::latch_device_lost("unit test");
        check(Diorama::device_lost(), "a fault latches");
        check(!Diorama::device_lost_reason().empty(), "and records where it happened");
        err.clear();
        check(!d.render(Camera{}, err), "a latched renderer refuses to render");
        check(err.find("device lost") != std::string::npos,
              "and says the device is gone rather than blaming the geometry");
        // Every upload path must be a no-op too — they submit command buffers of their own, and a
        // frame loop that keeps feeding a dead device is the failure this whole latch exists for.
        // With device_ null these would segfault if the guard were missing.
        d.set_mesh(ffa::world::RoomMesh{}, {}, {});
        d.set_sprites(ffa::world::SpriteBatch{}, {}, 0, {});
        d.set_models(ffa::world::RoomMesh{});
        check(Diorama::device_lost(), "and the uploads returned without clearing the latch");
        const auto& uploads = d.sprite_upload_stats();
        check(uploads.vertex_buffer_allocations == 0 && uploads.transfer_buffer_allocations == 0 &&
                  uploads.vertex_uploads == 0 && uploads.atlas_uploads == 0,
              "a lost device performs no sprite allocation or upload work");

        Diorama::latch_device_lost("a second, different fault");
        check(Diorama::device_lost_reason().find("unit test") != std::string::npos,
              "the latch is one-way: the FIRST fault is the one kept");
        Diorama::reset_device_lost_for_test();
        check(!Diorama::device_lost(), "and the test door clears it again");
    }

    std::println("{} checks, {} failure(s)", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
