// Core tests: SHA-1 against published vectors, and the IPS applier against both a case it MUST
// accept and several it MUST reject. An applier that only ever gets valid input is untested.

#include <cstdlib>
#include <print>
#include <string>
#include <vector>

#include "core/ips.h"
#include "core/sha1.h"

namespace {

int g_failures = 0;
int g_checks = 0;

void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) {
        ++g_failures;
        std::println("FAIL  {}", what);
    }
}

std::vector<std::uint8_t> bytes(std::string_view s) { return {s.begin(), s.end()}; }

std::string hash_of(std::string_view s) {
    const auto b = bytes(s);
    return ffa::to_hex(ffa::sha1(b));
}

void test_sha1() {
    // FIPS 180-2 / RFC 3174 vectors.
    check(hash_of("") == "da39a3ee5e6b4b0d3255bfef95601890afd80709", "sha1(empty)");
    check(hash_of("abc") == "a9993e364706816aba3e25717850c26c9cd0d89d", "sha1(abc)");
    check(hash_of("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") ==
              "84983e441c3bd26ebaae4aa1f95129e5e54670f1",
          "sha1(56-byte message — exercises the two-block tail)");

    // 1,000,000 'a' — the vector that catches a broken multi-block loop.
    std::vector<std::uint8_t> million(1000000, 'a');
    check(ffa::to_hex(ffa::sha1(million)) == "34aa973cd4c4daa4f61eeb2bdbad27316534016f",
          "sha1(1e6 x 'a')");

    ffa::Sha1Digest d{};
    check(ffa::parse_sha1("da39a3ee5e6b4b0d3255bfef95601890afd80709", d), "parse_sha1 accepts valid");
    check(!ffa::parse_sha1("da39a3ee", d), "parse_sha1 rejects short input");
    check(!ffa::parse_sha1("za39a3ee5e6b4b0d3255bfef95601890afd80709", d),
          "parse_sha1 rejects non-hex");
}

// Builds an IPS stream from records so the positive case is exact, not hand-waved.
std::vector<std::uint8_t> make_ips(const std::vector<std::vector<std::uint8_t>>& records,
                                   bool with_eof = true) {
    std::vector<std::uint8_t> p = bytes("PATCH");
    for (const auto& r : records) p.insert(p.end(), r.begin(), r.end());
    if (with_eof) {
        const auto e = bytes("EOF");
        p.insert(p.end(), e.begin(), e.end());
    }
    return p;
}

void test_ips() {
    const std::vector<std::uint8_t> base(16, 0x00);

    // Positive: a literal record and an RLE record, one of which extends the image.
    const auto patch = make_ips({
        {0x00, 0x00, 0x02, 0x00, 0x03, 0xAA, 0xBB, 0xCC},  // offset 2, len 3, literal
        {0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x04, 0x7F},  // offset 16, RLE 4 x 0x7F (grows)
    });
    const auto r = ffa::apply_ips(base, patch);
    check(r.ok, "IPS: valid patch applies");
    check(r.records == 2, "IPS: both records counted");
    check(r.bytes == 7, "IPS: RLE run counted expanded");
    check(r.grew && r.data.size() == 20, "IPS: image grew to 20 bytes");
    check(r.data[2] == 0xAA && r.data[3] == 0xBB && r.data[4] == 0xCC, "IPS: literal written");
    check(r.data[16] == 0x7F && r.data[19] == 0x7F, "IPS: RLE run written");
    check(r.data[0] == 0x00 && r.data[5] == 0x00, "IPS: untouched bytes preserved");

    // Negatives — each must FAIL, and failing must not yield a usable image.
    check(!ffa::apply_ips(base, bytes("NOTAPATCHEOF")).ok, "IPS: bad magic rejected");
    check(!ffa::apply_ips(base, bytes("PATCH")).ok, "IPS: header-only stream rejected");
    check(!ffa::apply_ips(base, make_ips({{0x00, 0x00, 0x02, 0x00, 0x03, 0xAA}})).ok,
          "IPS: truncated data record rejected");
    check(!ffa::apply_ips(base, make_ips({{0x00, 0x00, 0x02, 0x00, 0x03, 0xAA, 0xBB, 0xCC}},
                                         /*with_eof=*/false))
               .ok,
          "IPS: missing EOF rejected");
    check(!ffa::apply_ips(base, make_ips({{0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x11}})).ok,
          "IPS: zero-length RLE run rejected");
    check(!ffa::apply_ips(base, make_ips({})).ok, "IPS: patch with no records rejected");
}

}  // namespace

int main() {
    test_sha1();
    test_ips();
    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
