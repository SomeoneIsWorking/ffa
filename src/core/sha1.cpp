#include "core/sha1.h"

#include <cstring>
#include <string_view>

namespace ffa {
namespace {

constexpr std::uint32_t rotl(std::uint32_t v, int n) { return (v << n) | (v >> (32 - n)); }

void transform(std::uint32_t h[5], const std::uint8_t block[64]) {
    std::uint32_t w[80];
    for (int i = 0; i < 16; ++i) {
        w[i] = static_cast<std::uint32_t>(block[i * 4]) << 24 | static_cast<std::uint32_t>(block[i * 4 + 1]) << 16 |
               static_cast<std::uint32_t>(block[i * 4 + 2]) << 8 | static_cast<std::uint32_t>(block[i * 4 + 3]);
    }
    for (int i = 16; i < 80; ++i) w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);

    std::uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
    for (int i = 0; i < 80; ++i) {
        std::uint32_t f, k;
        if (i < 20) {
            f = (b & c) | (~b & d);
            k = 0x5A827999;
        } else if (i < 40) {
            f = b ^ c ^ d;
            k = 0x6ED9EBA1;
        } else if (i < 60) {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8F1BBCDC;
        } else {
            f = b ^ c ^ d;
            k = 0xCA62C1D6;
        }

        const std::uint32_t t = rotl(a, 5) + f + e + k + w[i];
        e                     = d;
        d                     = c;
        c                     = rotl(b, 30);
        b                     = a;
        a                     = t;
    }
    h[0] += a;
    h[1] += b;
    h[2] += c;
    h[3] += d;
    h[4] += e;
}

} // namespace

Sha1Digest sha1(std::span<const std::uint8_t> data) {
    std::uint32_t h[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};

    const std::size_t n = data.size();
    std::size_t off     = 0;
    for (; off + 64 <= n; off += 64) transform(h, data.data() + off);

    // Tail: remaining bytes, 0x80 terminator, zero pad, 64-bit big-endian bit length.
    std::uint8_t tail[128] = {};
    const std::size_t rest = n - off;
    std::memcpy(tail, data.data() + off, rest);
    tail[rest]                 = 0x80;
    const std::size_t tail_len = (rest < 56) ? 64 : 128;
    const std::uint64_t bits   = static_cast<std::uint64_t>(n) * 8;
    for (int i = 0; i < 8; ++i) tail[tail_len - 1 - i] = static_cast<std::uint8_t>(bits >> (i * 8));
    for (std::size_t i = 0; i < tail_len; i += 64) transform(h, tail + i);

    Sha1Digest out{};
    for (int i = 0; i < 5; ++i)
        for (int j = 0; j < 4; ++j) out[i * 4 + j] = static_cast<std::uint8_t>(h[i] >> (24 - j * 8));
    return out;
}

std::string to_hex(const Sha1Digest& digest) {
    static constexpr char kHex[] = "0123456789abcdef";
    std::string s(40, '\0');
    for (std::size_t i = 0; i < digest.size(); ++i) {
        s[i * 2]     = kHex[digest[i] >> 4];
        s[i * 2 + 1] = kHex[digest[i] & 0x0F];
    }
    return s;
}

bool parse_sha1(std::string_view hex, Sha1Digest& out) {
    if (hex.size() != 40) return false;
    Sha1Digest tmp{};
    for (std::size_t i = 0; i < 40; ++i) {
        const char c = hex[i];
        int v;
        if (c >= '0' && c <= '9') v = c - '0';
        else if (c >= 'a' && c <= 'f') v = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') v = c - 'A' + 10;
        else return false;
        tmp[i / 2] = static_cast<std::uint8_t>((tmp[i / 2] << 4) | v);
    }
    out = tmp;
    return true;
}

} // namespace ffa
