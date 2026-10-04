#include "core/png.h"

#include <cstring>
#include <format>
#include <fstream>
#include <vector>

namespace ffa {
namespace {

std::uint32_t crc32(std::span<const std::uint8_t> data, std::uint32_t crc = 0xFFFFFFFFu) {
    static std::uint32_t table[256];
    static bool built = false;
    if (!built) {
        for (std::uint32_t i = 0; i < 256; ++i) {
            std::uint32_t c = i;
            for (int k = 0; k < 8; ++k) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            table[i] = c;
        }
        built = true;
    }
    for (std::uint8_t b : data) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
    return crc;
}

std::uint32_t adler32(std::span<const std::uint8_t> data) {
    std::uint32_t a = 1, b = 0;
    for (std::uint8_t byte : data) {
        a = (a + byte) % 65521;
        b = (b + a) % 65521;
    }
    return b << 16 | a;
}

void push_be32(std::vector<std::uint8_t>& out, std::uint32_t v) {
    out.push_back(static_cast<std::uint8_t>(v >> 24));
    out.push_back(static_cast<std::uint8_t>(v >> 16));
    out.push_back(static_cast<std::uint8_t>(v >> 8));
    out.push_back(static_cast<std::uint8_t>(v));
}

void push_chunk(std::vector<std::uint8_t>& out, const char type[4], std::span<const std::uint8_t> payload) {
    push_be32(out, static_cast<std::uint32_t>(payload.size()));
    const std::size_t crc_start = out.size();
    out.insert(out.end(), type, type + 4);
    out.insert(out.end(), payload.begin(), payload.end());
    const std::uint32_t crc = crc32({out.data() + crc_start, out.size() - crc_start}) ^ 0xFFFFFFFFu;
    push_be32(out, crc);
}

} // namespace

bool write_png(const std::filesystem::path& path, std::span<const std::uint32_t> pixels, int width, int height,
               std::string& error) {
    if (width <= 0 || height <= 0) {
        error = std::format("refusing to write a {}x{} image", width, height);
        return false;
    }
    const std::size_t expected = static_cast<std::size_t>(width) * height;
    if (pixels.size() != expected) {
        error =
            std::format("{} pixels supplied for a {}x{} image ({} expected)", pixels.size(), width, height, expected);
        return false;
    }

    // Raw scanlines, each prefixed with filter type 0 (None).
    std::vector<std::uint8_t> raw;
    raw.reserve(expected * 4 + height);
    for (int y = 0; y < height; ++y) {
        raw.push_back(0);
        for (int x = 0; x < width; ++x) {
            const std::uint32_t p = pixels[static_cast<std::size_t>(y) * width + x];
            raw.push_back(static_cast<std::uint8_t>(p));
            raw.push_back(static_cast<std::uint8_t>(p >> 8));
            raw.push_back(static_cast<std::uint8_t>(p >> 16));
            raw.push_back(static_cast<std::uint8_t>(p >> 24));
        }
    }

    // zlib stream with stored deflate blocks (max 65535 bytes each).
    std::vector<std::uint8_t> z;
    z.push_back(0x78); // CMF: deflate, 32K window
    z.push_back(0x01); // FLG: no dictionary, fastest
    for (std::size_t off = 0; off < raw.size();) {
        const std::size_t n = std::min<std::size_t>(65535, raw.size() - off);
        const bool last     = (off + n) == raw.size();
        z.push_back(last ? 1 : 0);
        z.push_back(static_cast<std::uint8_t>(n));
        z.push_back(static_cast<std::uint8_t>(n >> 8));
        z.push_back(static_cast<std::uint8_t>(~n));
        z.push_back(static_cast<std::uint8_t>(~n >> 8));
        z.insert(z.end(), raw.begin() + off, raw.begin() + off + n);
        off += n;
    }
    push_be32(z, adler32(raw));

    std::vector<std::uint8_t> png = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};

    std::vector<std::uint8_t> ihdr;
    push_be32(ihdr, static_cast<std::uint32_t>(width));
    push_be32(ihdr, static_cast<std::uint32_t>(height));
    ihdr.push_back(8); // bit depth
    ihdr.push_back(6); // colour type: RGBA
    ihdr.push_back(0); // deflate
    ihdr.push_back(0); // adaptive filtering
    ihdr.push_back(0); // no interlace
    push_chunk(png, "IHDR", ihdr);
    push_chunk(png, "IDAT", z);
    push_chunk(png, "IEND", {});

    std::error_code ec;
    if (path.has_parent_path()) std::filesystem::create_directories(path.parent_path(), ec);
    std::ofstream out(path, std::ios::binary);
    if (!out) {
        error = std::format("cannot open {} for writing", path.string());
        return false;
    }
    out.write(reinterpret_cast<const char*>(png.data()), static_cast<std::streamsize>(png.size()));
    if (!out) {
        error = std::format("write to {} failed", path.string());
        return false;
    }
    return true;
}

// ── reading ─────────────────────────────────────────────────────────────────────────────────────
namespace {

// A DEFLATE bit reader. LSB-first within a byte, which is what the format specifies and the most
// common place to get it backwards.
class BitReader {
  public:
    explicit BitReader(std::span<const std::uint8_t> data) : data_(data) {}

    // Returns false when the stream ran out — a truncated file must fail, not read zeros.
    bool bits(int count, std::uint32_t& out) {
        std::uint32_t v = 0;
        for (int i = 0; i < count; ++i) {
            if (pos_ >= data_.size()) return false;
            v |= static_cast<std::uint32_t>((data_[pos_] >> bit_) & 1) << i;
            if (++bit_ == 8) {
                bit_ = 0;
                ++pos_;
            }
        }
        out = v;
        return true;
    }
    void align() {
        if (bit_) {
            bit_ = 0;
            ++pos_;
        }
    }
    bool take(std::size_t n, std::span<const std::uint8_t>& out) {
        if (pos_ + n > data_.size()) return false;
        out = data_.subspan(pos_, n);
        pos_ += n;
        return true;
    }
    std::size_t byte_pos() const { return pos_; }

  private:
    std::span<const std::uint8_t> data_;
    std::size_t pos_ = 0;
    int bit_         = 0;
};

// A canonical Huffman decoder built from code lengths, as DEFLATE specifies.
struct Huffman {
    std::vector<int> counts, symbols;

    bool build(const std::vector<int>& lengths) {
        counts.assign(16, 0);
        for (int l : lengths) {
            if (l < 0 || l > 15) return false;
            ++counts[l];
        }
        counts[0] = 0;
        // An over-subscribed table is a corrupt stream, not something to decode as best we can.
        int left = 1;
        for (int len = 1; len <= 15; ++len) {
            left <<= 1;
            left -= counts[len];
            if (left < 0) return false;
        }
        std::vector<int> offsets(16, 0);
        for (int len = 1; len < 15; ++len) offsets[len + 1] = offsets[len] + counts[len];
        symbols.assign(lengths.size(), 0);
        for (std::size_t sym = 0; sym < lengths.size(); ++sym) {
            if (lengths[sym]) symbols[offsets[lengths[sym]]++] = static_cast<int>(sym);
        }
        return true;
    }

    bool decode(BitReader& in, int& out) const {
        int code = 0, first = 0, index = 0;
        for (int len = 1; len <= 15; ++len) {
            std::uint32_t bit = 0;
            if (!in.bits(1, bit)) return false;
            code |= static_cast<int>(bit);
            const int count = counts[len];
            if (code - first < count) {
                out = symbols[index + code - first];
                return true;
            }
            index += count;
            first = (first + count) << 1;
            code <<= 1;
        }
        return false;
    }
};

constexpr int kLengthBase[29]  = {3,  4,  5,  6,  7,  8,  9,  10, 11,  13,  15,  17,  19,  23, 27,
                                  31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
constexpr int kLengthExtra[29] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2,
                                  2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
constexpr int kDistBase[30]  = {1,   2,   3,   4,   5,   7,    9,    13,   17,   25,   33,   49,   65,    97,    129,
                                193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577};
constexpr int kDistExtra[30] = {0, 0, 0, 0, 1, 1, 2, 2,  3,  3,  4,  4,  5,  5,  6,
                                6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};

bool inflate_block(BitReader& in, const Huffman& lit, const Huffman& dist, std::vector<std::uint8_t>& out,
                   std::string& error) {
    for (;;) {
        int sym = 0;
        if (!lit.decode(in, sym)) {
            error = "truncated or corrupt Huffman code";
            return false;
        }
        if (sym < 256) {
            out.push_back(static_cast<std::uint8_t>(sym));
        } else if (sym == 256) {
            return true;
        } else {
            sym -= 257;
            if (sym >= 29) {
                error = "invalid length symbol";
                return false;
            }
            std::uint32_t extra = 0;
            if (!in.bits(kLengthExtra[sym], extra)) {
                error = "truncated length";
                return false;
            }
            const int length = kLengthBase[sym] + static_cast<int>(extra);

            int dsym = 0;
            if (!dist.decode(in, dsym)) {
                error = "truncated distance code";
                return false;
            }
            if (dsym >= 30) {
                error = "invalid distance symbol";
                return false;
            }
            if (!in.bits(kDistExtra[dsym], extra)) {
                error = "truncated distance";
                return false;
            }
            const std::size_t distance = kDistBase[dsym] + extra;
            if (distance > out.size()) {
                error = "back-reference before the start of the stream";
                return false;
            }
            const std::size_t from = out.size() - distance;
            // Byte at a time on purpose: an overlapping copy is legal and is how runs are encoded.
            for (int i = 0; i < length; ++i) out.push_back(out[from + i]);
        }
    }
}

bool inflate(std::span<const std::uint8_t> zlib_stream, std::vector<std::uint8_t>& out, std::string& error) {
    if (zlib_stream.size() < 2) {
        error = "zlib stream is too short to have a header";
        return false;
    }
    const int cm = zlib_stream[0] & 0x0F;
    if (cm != 8) {
        error = std::format("zlib compression method {} is not deflate", cm);
        return false;
    }
    if ((zlib_stream[0] << 8 | zlib_stream[1]) % 31 != 0) {
        error = "bad zlib header check";
        return false;
    }
    if (zlib_stream[1] & 0x20) {
        error = "zlib preset dictionaries are not supported";
        return false;
    }

    BitReader in(zlib_stream.subspan(2));
    for (;;) {
        std::uint32_t final_block = 0, type = 0;
        if (!in.bits(1, final_block) || !in.bits(2, type)) {
            error = "truncated block header";
            return false;
        }
        if (type == 0) {
            in.align();
            std::span<const std::uint8_t> header;
            if (!in.take(4, header)) {
                error = "truncated stored block header";
                return false;
            }
            const std::size_t len  = header[0] | header[1] << 8;
            const std::size_t nlen = header[2] | header[3] << 8;
            if ((len ^ 0xFFFF) != nlen) {
                error = "stored block length check failed";
                return false;
            }
            std::span<const std::uint8_t> payload;
            if (!in.take(len, payload)) {
                error = "truncated stored block";
                return false;
            }
            out.insert(out.end(), payload.begin(), payload.end());
        } else if (type == 1 || type == 2) {
            Huffman lit, dist;
            if (type == 1) {
                // The fixed tables, as the format defines them.
                std::vector<int> ll(288), dl(30, 5);
                for (int i = 0; i < 288; ++i) ll[i] = i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8;
                if (!lit.build(ll) || !dist.build(dl)) {
                    error = "bad fixed Huffman table";
                    return false;
                }
            } else {
                std::uint32_t hlit = 0, hdist = 0, hclen = 0;
                if (!in.bits(5, hlit) || !in.bits(5, hdist) || !in.bits(4, hclen)) {
                    error = "truncated dynamic Huffman header";
                    return false;
                }
                hlit += 257;
                hdist += 1;
                hclen += 4;
                static constexpr int kOrder[19] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
                std::vector<int> clen(19, 0);
                for (std::uint32_t i = 0; i < hclen; ++i) {
                    std::uint32_t v = 0;
                    if (!in.bits(3, v)) {
                        error = "truncated code-length table";
                        return false;
                    }
                    clen[kOrder[i]] = static_cast<int>(v);
                }
                Huffman cl;
                if (!cl.build(clen)) {
                    error = "bad code-length table";
                    return false;
                }

                std::vector<int> lengths;
                lengths.reserve(hlit + hdist);
                while (lengths.size() < hlit + hdist) {
                    int sym = 0;
                    if (!cl.decode(in, sym)) {
                        error = "truncated code lengths";
                        return false;
                    }
                    if (sym < 16) {
                        lengths.push_back(sym);
                    } else if (sym == 16) {
                        if (lengths.empty()) {
                            error = "repeat with nothing to repeat";
                            return false;
                        }
                        std::uint32_t n = 0;
                        if (!in.bits(2, n)) {
                            error = "truncated repeat";
                            return false;
                        }
                        const int prev = lengths.back();
                        for (std::uint32_t i = 0; i < n + 3; ++i) lengths.push_back(prev);
                    } else if (sym == 17) {
                        std::uint32_t n = 0;
                        if (!in.bits(3, n)) {
                            error = "truncated zero run";
                            return false;
                        }
                        for (std::uint32_t i = 0; i < n + 3; ++i) lengths.push_back(0);
                    } else {
                        std::uint32_t n = 0;
                        if (!in.bits(7, n)) {
                            error = "truncated zero run";
                            return false;
                        }
                        for (std::uint32_t i = 0; i < n + 11; ++i) lengths.push_back(0);
                    }
                }
                if (lengths.size() != hlit + hdist) {
                    error = "code length run overran the table";
                    return false;
                }
                std::vector<int> ll(lengths.begin(), lengths.begin() + hlit);
                std::vector<int> dl(lengths.begin() + hlit, lengths.end());
                if (!lit.build(ll) || !dist.build(dl)) {
                    error = "bad dynamic Huffman table";
                    return false;
                }
            }
            if (!inflate_block(in, lit, dist, out, error)) return false;
        } else {
            error = "reserved deflate block type";
            return false;
        }
        if (final_block) return true;
    }
}

int paeth(int a, int b, int c) {
    const int p  = a + b - c;
    const int pa = std::abs(p - a), pb = std::abs(p - b), pc = std::abs(p - c);
    if (pa <= pb && pa <= pc) return a;
    return pb <= pc ? b : c;
}

} // namespace

bool read_png(std::span<const std::uint8_t> bytes, Image& out, std::string& error) {
    static constexpr std::uint8_t kSignature[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    if (bytes.size() < 8 || std::memcmp(bytes.data(), kSignature, 8) != 0) {
        error = "not a PNG (signature does not match)";
        return false;
    }

    int width = 0, height = 0, depth = 0, colour = 0, interlace = 0;
    std::vector<std::uint8_t> idat, palette, trns;
    bool seen_ihdr = false;

    std::size_t at = 8;
    while (at + 8 <= bytes.size()) {
        const std::uint32_t len = bytes[at] << 24 | bytes[at + 1] << 16 | bytes[at + 2] << 8 | bytes[at + 3];
        const char* type        = reinterpret_cast<const char*>(bytes.data() + at + 4);
        if (at + 12 + len > bytes.size()) {
            error = "chunk runs past the end of the file";
            return false;
        }
        const std::uint8_t* payload = bytes.data() + at + 8;

        if (std::memcmp(type, "IHDR", 4) == 0) {
            if (len < 13) {
                error = "IHDR is too short";
                return false;
            }
            width     = payload[0] << 24 | payload[1] << 16 | payload[2] << 8 | payload[3];
            height    = payload[4] << 24 | payload[5] << 16 | payload[6] << 8 | payload[7];
            depth     = payload[8];
            colour    = payload[9];
            interlace = payload[12];
            seen_ihdr = true;
        } else if (std::memcmp(type, "PLTE", 4) == 0) {
            palette.assign(payload, payload + len);
        } else if (std::memcmp(type, "tRNS", 4) == 0) {
            trns.assign(payload, payload + len);
        } else if (std::memcmp(type, "IDAT", 4) == 0) {
            idat.insert(idat.end(), payload, payload + len);
        } else if (std::memcmp(type, "IEND", 4) == 0) {
            break;
        }
        at += 12 + len;
    }

    if (!seen_ihdr) {
        error = "no IHDR chunk";
        return false;
    }
    if (width <= 0 || height <= 0) {
        error = std::format("nonsense image size {}x{}", width, height);
        return false;
    }
    // Named refusals. A decoder that approximated any of these would corrupt artwork in a way that
    // looks like a mistake in the art rather than in the reader.
    if (depth != 8) {
        error = std::format("{}-bit samples are not supported, only 8", depth);
        return false;
    }
    if (interlace != 0) {
        error = "interlaced PNGs are not supported";
        return false;
    }
    if (colour != 0 && colour != 2 && colour != 3 && colour != 4 && colour != 6) {
        error = std::format("PNG colour type {} is not supported", colour);
        return false;
    }
    if (colour == 3 && palette.empty()) {
        error = "palette image with no PLTE chunk";
        return false;
    }
    if (idat.empty()) {
        error = "no image data (no IDAT chunk)";
        return false;
    }

    std::vector<std::uint8_t> raw;
    if (!inflate(idat, raw, error)) return false;

    const int channels         = colour == 0 ? 1 : colour == 2 ? 3 : colour == 3 ? 1 : colour == 4 ? 2 : 4;
    const std::size_t stride   = static_cast<std::size_t>(width) * channels;
    const std::size_t expected = (stride + 1) * height;
    if (raw.size() < expected) {
        error = std::format("image data is {} bytes, expected {} for {}x{} — truncated", raw.size(), expected, width,
                            height);
        return false;
    }

    // Undo the per-scanline filters.
    std::vector<std::uint8_t> image(stride * height);
    for (int y = 0; y < height; ++y) {
        const std::uint8_t filter = raw[y * (stride + 1)];
        const std::uint8_t* src   = raw.data() + y * (stride + 1) + 1;
        std::uint8_t* dst         = image.data() + y * stride;
        const std::uint8_t* prev  = y ? image.data() + (y - 1) * stride : nullptr;
        for (std::size_t x = 0; x < stride; ++x) {
            const int a = x >= static_cast<std::size_t>(channels) ? dst[x - channels] : 0;
            const int b = prev ? prev[x] : 0;
            const int c = (prev && x >= static_cast<std::size_t>(channels)) ? prev[x - channels] : 0;
            int v       = src[x];
            switch (filter) {
            case 0: break;
            case 1: v += a; break;
            case 2: v += b; break;
            case 3: v += (a + b) / 2; break;
            case 4: v += paeth(a, b, c); break;
            default: error = std::format("unknown scanline filter {} on row {}", filter, y); return false;
            }
            dst[x] = static_cast<std::uint8_t>(v);
        }
    }

    Image result;
    result.width  = width;
    result.height = height;
    result.pixels.resize(static_cast<std::size_t>(width) * height);
    for (int i = 0; i < width * height; ++i) {
        const std::uint8_t* px = image.data() + static_cast<std::size_t>(i) * channels;
        std::uint8_t r = 0, g = 0, b = 0, a = 255;
        switch (colour) {
        case 0: r = g = b = px[0]; break;
        case 2:
            r = px[0];
            g = px[1];
            b = px[2];
            break;
        case 4:
            r = g = b = px[0];
            a         = px[1];
            break;
        case 6:
            r = px[0];
            g = px[1];
            b = px[2];
            a = px[3];
            break;
        case 3: {
            const std::size_t idx = px[0];
            if (idx * 3 + 2 >= palette.size()) {
                error = std::format("palette index {} is outside the {}-entry PLTE", idx, palette.size() / 3);
                return false;
            }
            r = palette[idx * 3];
            g = palette[idx * 3 + 1];
            b = palette[idx * 3 + 2];
            if (idx < trns.size()) a = trns[idx];
            break;
        }
        }
        result.pixels[i] = static_cast<std::uint32_t>(r) | static_cast<std::uint32_t>(g) << 8 |
                           static_cast<std::uint32_t>(b) << 16 | static_cast<std::uint32_t>(a) << 24;
    }
    out = std::move(result);
    return true;
}

bool read_png(const std::filesystem::path& path, Image& out, std::string& error) {
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        error = std::format("cannot open {}", path.string());
        return false;
    }
    const std::vector<std::uint8_t> bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    if (bytes.empty()) {
        error = std::format("{} is empty", path.string());
        return false;
    }
    if (!read_png(bytes, out, error)) {
        error = std::format("{}: {}", path.filename().string(), error);
        return false;
    }
    return true;
}

// ── the reader's self-test ──────────────────────────────────────────────────────────────────────
// A 16x16 RGBA image written by zlib at level 9, so its single deflate block is DYNAMIC HUFFMAN —
// a form this file's own writer cannot produce and therefore cannot accidentally be tested by. Its
// scanlines cycle through all five PNG filters (none, sub, up, average, paeth), because an
// unfilter bug is silent: the image still decodes, it is just wrong, and it looks like a mistake in
// the artwork rather than in the reader.
//
// Pixel (x,y) is (x*17, y*17, x*y*3, 255 or 128) — checked below, not merely decoded without error.
namespace {
constexpr std::uint8_t kSelfTestPng[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00,
    0x10, 0x00, 0x00, 0x00, 0x10, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0xf3, 0xff, 0x61, 0x00, 0x00, 0x01, 0xa0, 0x49,
    0x44, 0x41, 0x54, 0x78, 0xda, 0xad, 0x90, 0x31, 0x4e, 0x1b, 0x51, 0x14, 0x45, 0x5f, 0x20, 0xb2, 0xf8, 0x8a, 0x65,
    0x6b, 0xac, 0x58, 0x58, 0x31, 0x8c, 0x98, 0x89, 0x85, 0x15, 0x0b, 0x57, 0x2e, 0xa1, 0x74, 0x03, 0x51, 0xca, 0xd7,
    0x78, 0x01, 0x23, 0xd8, 0x40, 0x86, 0x6e, 0xbe, 0x9b, 0xe0, 0x0d, 0x80, 0xe4, 0x26, 0x4d, 0x92, 0xe6, 0xd5, 0xee,
    0xa6, 0x83, 0xd6, 0x15, 0xbd, 0x0b, 0x36, 0x60, 0xd8, 0xc1, 0xe5, 0x0e, 0x72, 0xc0, 0x14, 0x96, 0x8c, 0x44, 0x71,
    0x34, 0xf7, 0x9f, 0x62, 0xf4, 0x74, 0x44, 0x44, 0x7c, 0x20, 0x82, 0x98, 0xf4, 0x48, 0x9f, 0x28, 0x5d, 0xc2, 0x6f,
    0x4a, 0x46, 0x64, 0x4c, 0x8c, 0x2e, 0xe7, 0x77, 0x4a, 0x66, 0x64, 0x4e, 0x40, 0xf7, 0x41, 0x02, 0x41, 0x20, 0x9b,
    0xb2, 0xc4, 0x90, 0x64, 0xeb, 0xba, 0x0d, 0x2e, 0x91, 0x60, 0x93, 0x94, 0x88, 0x1b, 0x4a, 0x50, 0xce, 0x24, 0xa8,
    0x72, 0xd7, 0x48, 0x9d, 0x34, 0xe8, 0x9a, 0x74, 0x21, 0x77, 0x44, 0x5a, 0xa4, 0x4d, 0xd7, 0xa1, 0xeb, 0xf2, 0x57,
    0xb1, 0x78, 0xe7, 0x4a, 0xe2, 0xdc, 0xd6, 0xd0, 0x39, 0x97, 0x39, 0xf7, 0x89, 0xbb, 0x4c, 0x2a, 0xa4, 0x4a, 0x17,
    0xd0, 0xd5, 0xb8, 0x3f, 0x93, 0x3a, 0xd9, 0xa6, 0x6b, 0xd0, 0x7d, 0xe1, 0x6e, 0xca, 0xc7, 0xa7, 0x0b, 0x78, 0x8e,
    0x48, 0x29, 0x13, 0x71, 0xdc, 0xe5, 0xff, 0xd0, 0xf1, 0x9a, 0x97, 0xf7, 0x0a, 0xa7, 0x8c, 0xa8, 0x55, 0xc4, 0x1a,
    0xa2, 0xa7, 0x5d, 0xf4, 0xf5, 0x08, 0xaa, 0xdf, 0x7d, 0xa2, 0x03, 0xa4, 0x7a, 0x86, 0x91, 0x9e, 0x63, 0xac, 0x17,
    0x30, 0xbd, 0xf2, 0xb9, 0xfe, 0xc3, 0x54, 0x27, 0x98, 0xe9, 0x0d, 0xe6, 0x7a, 0x0b, 0xe8, 0x1d, 0x23, 0x26, 0x45,
    0xc4, 0x9a, 0x2c, 0xc1, 0x38, 0xb5, 0x6c, 0x5d, 0xf7, 0x0e, 0x11, 0x7f, 0x14, 0x11, 0xd7, 0x0b, 0xe6, 0xdc, 0x2e,
    0xf9, 0x4d, 0xb7, 0x47, 0x17, 0x71, 0x7f, 0x5d, 0x15, 0x91, 0x17, 0xf0, 0x44, 0x91, 0x3a, 0x5d, 0x83, 0xbb, 0xb9,
    0x20, 0xa2, 0xe3, 0x35, 0xcf, 0xef, 0x02, 0x63, 0x44, 0x0b, 0x11, 0xdb, 0x11, 0x7a, 0x36, 0x40, 0xdf, 0xce, 0xa1,
    0x76, 0xe5, 0x13, 0x9b, 0x20, 0xb5, 0x5b, 0x8c, 0xec, 0x01, 0x63, 0xab, 0xc0, 0xec, 0xc0, 0xe7, 0x76, 0x82, 0xa9,
    0x9d, 0x62, 0x66, 0xbf, 0x30, 0xb7, 0xbf, 0x80, 0x5d, 0x33, 0x62, 0x5e, 0x44, 0x8c, 0x64, 0x09, 0xc6, 0x89, 0xb2,
    0x75, 0xdd, 0x3b, 0x44, 0x4c, 0x8b, 0x88, 0xab, 0x82, 0x85, 0xaf, 0x82, 0x39, 0xd7, 0x22, 0xfb, 0x74, 0x6d, 0xba,
    0x6f, 0xdc, 0x9d, 0xb7, 0x44, 0x0c, 0x17, 0x11, 0x5b, 0x74, 0x6d, 0xee, 0xce, 0x02, 0x30, 0x22, 0xba, 0x88, 0x31,
    0x40, 0x0f, 0x17, 0xe8, 0x63, 0x02, 0xc5, 0x9d, 0x4f, 0x50, 0x41, 0x8a, 0x43, 0x8c, 0x70, 0x8a, 0x31, 0x2e, 0x61,
    0xb8, 0xf6, 0x39, 0xee, 0x31, 0xc5, 0x0e, 0x66, 0x38, 0xc6, 0x1c, 0x3f, 0x01, 0xfc, 0xf1, 0x8f, 0x71, 0xd5, 0xd0,
    0x59, 0x08, 0xe9, 0xcb, 0x09, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
};
} // namespace

bool png_selftest(std::string& error) {
    Image img;
    if (!read_png(std::span<const std::uint8_t>(kSelfTestPng, sizeof kSelfTestPng), img, error)) {
        error = std::format("the self-test image did not decode at all: {}", error);
        return false;
    }
    if (img.width != 16 || img.height != 16) {
        error = std::format("self-test image decoded as {}x{}, expected 16x16", img.width, img.height);
        return false;
    }
    for (int y = 0; y < 16; ++y) {
        for (int x = 0; x < 16; ++x) {
            const std::uint32_t got  = img.pixels[static_cast<std::size_t>(y) * 16 + x];
            const std::uint32_t want = static_cast<std::uint32_t>((x * 17) & 0xFF) |
                                       static_cast<std::uint32_t>((y * 17) & 0xFF) << 8 |
                                       static_cast<std::uint32_t>((x * y * 3) & 0xFF) << 16 |
                                       static_cast<std::uint32_t>((x + y) % 5 ? 255 : 128) << 24;
            if (got != want) {
                error = std::format("pixel ({},{}) decoded as {:08x}, expected {:08x} — the reader is WRONG, not "
                                    "merely unproven (this row uses filter {})",
                                    x, y, got, want, y % 5);
                return false;
            }
        }
    }
    return true;
}

} // namespace ffa
