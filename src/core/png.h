// Minimal PNG reader and writer.
//
// Deliberately dependency-free. The writer emits stored (uncompressed) deflate blocks, so there is
// no zlib or libpng to vendor; files are larger than an optimised encoder would produce and nothing
// in the game's hot path writes one.
//
// The READER has to be a real one, because it reads files other programs wrote: hand-designed
// artwork comes out of an image editor, and those are compressed with dynamic Huffman coding. So
// inflate is implemented properly rather than only handling what this writer happens to emit —
// a decoder that quietly mishandled a block type would corrupt artwork rather than fail.
#pragma once

#include <cstdint>
#include <filesystem>
#include <span>
#include <string>
#include <vector>

namespace ffa {

// `pixels` is RGBA8888, `width * height` entries, row-major from the top.
bool write_png(const std::filesystem::path& path, std::span<const std::uint32_t> pixels, int width,
               int height, std::string& error);

struct Image {
    int width = 0, height = 0;
    std::vector<std::uint32_t> pixels;   // RGBA8888, row-major from the top
    bool empty() const { return pixels.empty(); }
};

// Reads a PNG. Returns false with `error` naming what was wrong; `out` is left untouched on
// failure, never half-filled. Every unsupported variant is REJECTED by name rather than decoded
// approximately: 8-bit greyscale, RGB, palette and RGBA are supported, and anything else (16-bit
// samples, interlaced) says so, because artwork that silently decoded wrong would look like a
// mistake in the art rather than in the reader.
bool read_png(const std::filesystem::path& path, Image& out, std::string& error);

// Same, from bytes already in memory — used by the self-test, which carries a known-good
// compressed image so the Huffman paths are exercised by something this writer cannot produce.
bool read_png(std::span<const std::uint8_t> bytes, Image& out, std::string& error);

// Feeds the reader an image whose decoding it MUST get right, and checks the pixels. Returns false
// with `error` on any mismatch. This exists because a decoder is exactly the kind of component that
// fails silently, and a reader nobody proved can decode is a reader nobody should trust.
bool png_selftest(std::string& error);

}  // namespace ffa
