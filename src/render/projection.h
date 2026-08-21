// Camera-basis to SDL_GPU clip-space projection.
#pragma once

#include "render/camera_view.h"

namespace ffa::render {

void make_view_matrix(const CameraBasis& basis, float out[16]);
void make_perspective_matrix(float fov_degrees, float aspect, float near_plane, float far_plane, float out[16]);
void make_orthographic_matrix(float half_width, float half_height, float near_plane, float far_plane, float out[16]);
void multiply_matrices(const float lhs[16], const float rhs[16], float out[16]);

} // namespace ffa::render
