#include "render/projection.h"

#include <cmath>
#include <cstring>

namespace ffa::render {
namespace {

void identity(float matrix[16]) {
    std::memset(matrix, 0, sizeof(float) * 16);
    matrix[0] = matrix[5] = matrix[10] = matrix[15] = 1.0f;
}

} // namespace

void multiply_matrices(const float lhs[16], const float rhs[16], float out[16]) {
    float product[16];
    for (int column = 0; column < 4; ++column) {
        for (int row = 0; row < 4; ++row) {
            product[column * 4 + row] = lhs[0 * 4 + row] * rhs[column * 4 + 0] +
                                        lhs[1 * 4 + row] * rhs[column * 4 + 1] +
                                        lhs[2 * 4 + row] * rhs[column * 4 + 2] + lhs[3 * 4 + row] * rhs[column * 4 + 3];
        }
    }
    std::memcpy(out, product, sizeof(product));
}

void make_view_matrix(const CameraBasis& basis, float out[16]) {
    const float* eye     = basis.eye;
    const float* forward = basis.forward;
    const float* right   = basis.right;
    const float* up      = basis.up;
    identity(out);
    out[0]  = right[0];
    out[4]  = right[1];
    out[8]  = right[2];
    out[1]  = up[0];
    out[5]  = up[1];
    out[9]  = up[2];
    out[2]  = -forward[0];
    out[6]  = -forward[1];
    out[10] = -forward[2];
    out[12] = -(right[0] * eye[0] + right[1] * eye[1] + right[2] * eye[2]);
    out[13] = -(up[0] * eye[0] + up[1] * eye[1] + up[2] * eye[2]);
    out[14] = forward[0] * eye[0] + forward[1] * eye[1] + forward[2] * eye[2];
}

void make_perspective_matrix(float fov_degrees, float aspect, float near_plane, float far_plane, float out[16]) {
    const float tangent = 1.0f / std::tan(fov_degrees * 3.14159265f / 360.0f);
    std::memset(out, 0, sizeof(float) * 16);
    out[0]  = tangent / aspect;
    out[5]  = tangent;
    out[10] = far_plane / (near_plane - far_plane);
    out[11] = -1.0f;
    out[14] = (near_plane * far_plane) / (near_plane - far_plane);
}

void make_orthographic_matrix(float half_width, float half_height, float near_plane, float far_plane, float out[16]) {
    std::memset(out, 0, sizeof(float) * 16);
    out[0]  = 1.0f / half_width;
    out[5]  = 1.0f / half_height;
    out[10] = 1.0f / (near_plane - far_plane);
    out[14] = near_plane / (near_plane - far_plane);
    out[15] = 1.0f;
}

} // namespace ffa::render
