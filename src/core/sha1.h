// SHA-1 over a byte span. Used for exact local content identity (ROM provisioning and coherent
// save-state sidecars), never for authentication or other security decisions.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <span>
#include <string>

namespace ffa {

using Sha1Digest = std::array<std::uint8_t, 20>;

Sha1Digest sha1(std::span<const std::uint8_t> data);

// Lowercase hex, 40 characters.
std::string to_hex(const Sha1Digest& digest);

// Parses 40 hex characters. Returns false (leaving `out` untouched) on anything else, so a typo in a
// hash table is a hard failure rather than a silently-never-matching entry.
bool parse_sha1(std::string_view hex, Sha1Digest& out);

} // namespace ffa
