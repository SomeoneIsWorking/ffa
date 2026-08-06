// Minimal PNG writer for screenshots and extraction output.
//
// Deliberately dependency-free: it emits stored (uncompressed) deflate blocks, so there is no zlib
// or libpng to vendor for what is fundamentally a debugging and asset-dump convenience. Files are
// larger than an optimised encoder would produce; nothing in the game's hot path writes one.
#pragma once

#include <cstdint>
#include <filesystem>
#include <span>
#include <string>

namespace ffa {

// `pixels` is RGBA8888, `width * height` entries, row-major from the top.
bool write_png(const std::filesystem::path& path, std::span<const std::uint32_t> pixels, int width,
               int height, std::string& error);

}  // namespace ffa
