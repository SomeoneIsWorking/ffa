#include "core/ips.h"

#include <format>

namespace ffa {
namespace {

constexpr std::size_t kMaxImage = 8u * 1024 * 1024;  // sanity ceiling; no GB image is near this

IpsResult fail(std::string msg) {
    IpsResult r;
    r.ok = false;
    r.error = std::move(msg);
    return r;
}

std::uint32_t be24(std::span<const std::uint8_t> p, std::size_t i) {
    return static_cast<std::uint32_t>(p[i]) << 16 | static_cast<std::uint32_t>(p[i + 1]) << 8 |
           static_cast<std::uint32_t>(p[i + 2]);
}

std::uint16_t be16(std::span<const std::uint8_t> p, std::size_t i) {
    return static_cast<std::uint16_t>(static_cast<std::uint16_t>(p[i]) << 8 | p[i + 1]);
}

}  // namespace

IpsResult apply_ips(std::span<const std::uint8_t> base, std::span<const std::uint8_t> patch) {
    if (patch.size() < 8) return fail("patch is too short to be an IPS file");
    if (!(patch[0] == 'P' && patch[1] == 'A' && patch[2] == 'T' && patch[3] == 'C' &&
          patch[4] == 'H')) {
        return fail("missing IPS 'PATCH' magic");
    }

    IpsResult r;
    r.data.assign(base.begin(), base.end());

    std::size_t i = 5;
    bool saw_eof = false;
    while (i + 3 <= patch.size()) {
        if (patch[i] == 'E' && patch[i + 1] == 'O' && patch[i + 2] == 'F') {
            saw_eof = true;
            i += 3;
            break;
        }
        const std::uint32_t offset = be24(patch, i);
        i += 3;
        if (i + 2 > patch.size()) return fail("truncated IPS record header");
        const std::uint16_t len = be16(patch, i);
        i += 2;

        std::size_t write_len;
        std::uint8_t rle_value = 0;
        const std::uint8_t* src = nullptr;
        if (len == 0) {
            if (i + 3 > patch.size()) return fail("truncated IPS RLE record");
            write_len = be16(patch, i);
            i += 2;
            rle_value = patch[i];
            i += 1;
            if (write_len == 0) return fail(std::format("zero-length RLE run at offset {:#x}", offset));
        } else {
            if (i + len > patch.size()) return fail("truncated IPS data record");
            write_len = len;
            src = patch.data() + i;
            i += len;
        }

        const std::size_t end = static_cast<std::size_t>(offset) + write_len;
        if (end > kMaxImage) return fail(std::format("IPS record writes past sanity ceiling ({:#x})", end));
        if (end > r.data.size()) {
            // ZERO, not $ff. Standard IPS appliers (Lunar IPS, Flips) pad an expanded image with
            // 0x00; $ff is the erased-flash convention and is wrong here. Padding with $ff produced
            // a DX image whose header checksum still passed — the header lives in the base region,
            // so it cannot catch this — but which rendered garbage while running its logic fine.
            r.data.resize(end, 0x00);
            r.grew = true;
        }
        if (src) {
            std::copy(src, src + write_len, r.data.begin() + offset);
        } else {
            std::fill_n(r.data.begin() + offset, write_len, rle_value);
        }
        r.records += 1;
        r.bytes += write_len;
    }

    if (!saw_eof) return fail("IPS stream ended without an EOF marker");

    // Optional 3-byte truncation extension after EOF.
    if (i + 3 <= patch.size()) {
        const std::size_t truncate_to = be24(patch, i);
        if (truncate_to < r.data.size()) r.data.resize(truncate_to);
    }

    if (r.records == 0) return fail("IPS patch contains no records");

    r.ok = true;
    return r;
}

}  // namespace ffa
