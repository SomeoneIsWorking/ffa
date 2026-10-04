// IPS patch application, used to derive the DX (GBC colour) image from the base ROM in memory.
//
// Strict by design: a malformed or truncated patch is an ERROR, never a partially-applied image.
// A diagnostic that quietly returns "the unpatched ROM" would look exactly like success.
#pragma once

#include <cstdint>
#include <span>
#include <string>
#include <vector>

namespace ffa {

struct IpsResult {
    bool ok = false;
    std::string error; // populated iff !ok
    std::vector<std::uint8_t> data;
    std::size_t records = 0;     // records applied
    std::size_t bytes   = 0;     // payload bytes written (RLE runs counted expanded)
    bool grew           = false; // true if the patch extended the image beyond the base size
};

// Applies `patch` to a copy of `base`. The image may grow (the DX patch expands 256 KiB to 1 MiB).
IpsResult apply_ips(std::span<const std::uint8_t> base, std::span<const std::uint8_t> patch);

} // namespace ffa
