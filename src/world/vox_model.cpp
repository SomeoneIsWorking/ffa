#include "world/vox_model.h"

#include <cstring>
#include <format>
#include <fstream>
#include <span>

#include "lucent/log.h"

namespace ffa::world {
namespace {

// A cursor that cannot read past the end. Every read is checked, because the alternative in a
// binary parser is reading a length out of a truncated file and then trusting it.
struct Cursor {
    std::span<const std::uint8_t> data;
    std::size_t at = 0;

    bool need(std::size_t n) const { return at + n <= data.size(); }
    std::uint8_t u8() { return data[at++]; }
    std::uint32_t u32() {
        const std::uint32_t v = static_cast<std::uint32_t>(data[at]) |
                                static_cast<std::uint32_t>(data[at + 1]) << 8 |
                                static_cast<std::uint32_t>(data[at + 2]) << 16 |
                                static_cast<std::uint32_t>(data[at + 3]) << 24;
        at += 4;
        return v;
    }
};

void put_u32(std::vector<std::uint8_t>& out, std::uint32_t v) {
    out.push_back(static_cast<std::uint8_t>(v));
    out.push_back(static_cast<std::uint8_t>(v >> 8));
    out.push_back(static_cast<std::uint8_t>(v >> 16));
    out.push_back(static_cast<std::uint8_t>(v >> 24));
}

void put_id(std::vector<std::uint8_t>& out, const char id[5]) {
    for (int i = 0; i < 4; ++i) out.push_back(static_cast<std::uint8_t>(id[i]));
}

}  // namespace

bool VoxModel::solid(int x, int y, int z) const {
    if (x < 0 || y < 0 || z < 0 || x >= size_x || y >= size_y || z >= size_z) return false;
    const std::size_t i = (static_cast<std::size_t>(z) * size_y + y) * size_x + x;
    return i < occupancy.size() && occupancy[i] != 0;
}

bool parse_vox(std::span<const std::uint8_t> data, VoxModel& out, std::string& error) {
    out = VoxModel{};
    Cursor c{data, 0};
    if (!c.need(8)) {
        error = std::format("not a .vox file: {} byte(s), a header alone needs 8", data.size());
        return false;
    }
    if (std::memcmp(data.data(), "VOX ", 4) != 0) {
        error = std::format("not a .vox file: it starts with {:02x} {:02x} {:02x} {:02x}, not 'VOX '",
                            data[0], data[1], data[2], data[3]);
        return false;
    }
    c.at = 4;
    const std::uint32_t version = c.u32();

    bool have_size = false, have_xyzi = false, have_palette = false;
    int models_seen = 0;

    // MAIN's children are a flat run of chunks; a chunk this reader does not know is SKIPPED by its
    // own declared size, which is what the format is chunked for. Skipping by guesswork is how a
    // parser starts reading a material chunk as voxels.
    while (c.need(12)) {
        char id[5] = {};
        for (int i = 0; i < 4; ++i) id[i] = static_cast<char>(c.u8());
        const std::uint32_t content = c.u32();
        const std::uint32_t children = c.u32();
        if (!c.need(content)) {
            error = std::format("chunk '{}' claims {} content byte(s) but only {} remain — the file "
                                "is truncated",
                                id, content, data.size() - c.at);
            return false;
        }
        const std::size_t content_at = c.at;

        if (std::memcmp(id, "MAIN", 4) == 0) {
            // MAIN holds everything in its CHILDREN, so the cursor walks into them rather than over.
            c.at = content_at + content;
            (void)children;
            continue;
        }
        if (std::memcmp(id, "SIZE", 4) == 0 && content >= 12) {
            // Only the FIRST model in a multi-model file is used, and a file with more says so.
            if (!have_size) {
                out.size_x = static_cast<int>(c.u32());
                out.size_y = static_cast<int>(c.u32());
                out.size_z = static_cast<int>(c.u32());
                have_size = true;
            }
            ++models_seen;
        } else if (std::memcmp(id, "XYZI", 4) == 0 && content >= 4 && !have_xyzi) {
            const std::uint32_t n = c.u32();
            if (content < 4 + n * 4) {
                error = std::format("XYZI says {} voxel(s) but the chunk only holds {} byte(s)", n,
                                    content);
                return false;
            }
            out.voxels.reserve(n);
            for (std::uint32_t i = 0; i < n; ++i) {
                VoxModel::Voxel v;
                v.x = c.u8();
                v.y = c.u8();
                v.z = c.u8();
                v.colour = c.u8();
                out.voxels.push_back(v);
            }
            have_xyzi = true;
        } else if (std::memcmp(id, "RGBA", 4) == 0 && content >= 256 * 4) {
            // The format's own quirk: entry i of the chunk is the colour of palette INDEX i+1, and
            // index 0 is never used. Off by one here tints the whole model one colour along.
            for (int i = 0; i < 256; ++i) {
                const std::uint8_t r = c.u8(), g = c.u8(), b = c.u8(), a = c.u8();
                const std::uint32_t rgba = static_cast<std::uint32_t>(r) |
                                           static_cast<std::uint32_t>(g) << 8 |
                                           static_cast<std::uint32_t>(b) << 16 |
                                           static_cast<std::uint32_t>(a) << 24;
                if (i + 1 < 256) out.palette[static_cast<std::size_t>(i) + 1] = rgba;
            }
            have_palette = true;
        }
        c.at = content_at + content;
    }

    if (!have_size || !have_xyzi) {
        error = std::format("version {} file has no {} chunk — nothing to draw", version,
                            !have_size ? "SIZE" : "XYZI");
        return false;
    }
    if (out.voxels.empty()) {
        error = "the model contains zero voxels";
        return false;
    }
    if (!have_palette) {
        // Refused rather than substituted. MagicaVoxel's default palette could be embedded here,
        // but then a file that lost its colours would render in colours nobody chose and look
        // merely ugly instead of broken.
        error = "no RGBA chunk: this file carries no palette, and no palette is invented for it";
        return false;
    }
    if (models_seen > 1) {
        lucent::warn("world", "the file holds {} models; only the first is used", models_seen);
    }
    // A voxel outside the declared size would index off the occupancy grid. Reported with its
    // coordinates rather than clamped.
    for (const auto& v : out.voxels) {
        if (v.x >= out.size_x || v.y >= out.size_y || v.z >= out.size_z) {
            error = std::format("voxel at ({},{},{}) lies outside the declared size {}x{}x{}", v.x,
                                v.y, v.z, out.size_x, out.size_y, out.size_z);
            return false;
        }
    }
    out.occupancy.assign(static_cast<std::size_t>(out.size_x) * out.size_y * out.size_z, 0);
    for (const auto& v : out.voxels) {
        out.occupancy[(static_cast<std::size_t>(v.z) * out.size_y + v.y) * out.size_x + v.x] = 1;
    }
    return true;
}

bool read_vox(const std::filesystem::path& path, VoxModel& out, std::string& error) {
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        error = std::format("cannot open {}", path.string());
        return false;
    }
    const std::vector<std::uint8_t> bytes{std::istreambuf_iterator<char>(in),
                                          std::istreambuf_iterator<char>()};
    if (!parse_vox(bytes, out, error)) {
        error = std::format("{}: {}", path.filename().string(), error);
        return false;
    }
    return true;
}

bool VoxLibrary::load(const std::filesystem::path& dir, const std::vector<std::string>& names,
                      std::string& error) {
    models_.clear();
    mtimes_.clear();
    missing_.clear();
    dir_ = dir;
    if (names.empty()) return true;

    for (const auto& name : names) {
        const auto path = dir / (name + ".vox");
        VoxModel model;
        std::string why;
        if (!read_vox(path, model, why)) {
            missing_.push_back(why);
            continue;
        }
        std::error_code ec;
        mtimes_[name] = std::filesystem::last_write_time(path, ec);
        models_[name] = std::move(model);
    }

    if (missing_.empty()) {
        lucent::info("world", "voxel models: {} of {} loaded from {}", models_.size(), names.size(),
                     dir.string());
    } else {
        std::string list;
        for (const auto& m : missing_) list += (list.empty() ? "" : "; ") + m;
        lucent::warn("world",
                     "voxel models: {} of {} loaded from {} — DID NOT LOAD: {}. Those objects fall "
                     "back to the game's own pixels",
                     models_.size(), names.size(), dir.string(), list);
    }
    if (models_.empty() && !missing_.empty()) {
        error = std::format("none of the {} requested voxel model(s) loaded", names.size());
        return false;
    }
    return true;
}

bool VoxLibrary::reload_if_changed(const std::vector<std::string>& names) {
    bool changed = names.size() != mtimes_.size() + missing_.size();
    if (!changed) {
        for (const auto& [name, was] : mtimes_) {
            std::error_code ec;
            const auto now = std::filesystem::last_write_time(dir_ / (name + ".vox"), ec);
            if (ec || now != was) { changed = true; break; }
        }
    }
    if (!changed) return false;
    std::string error;
    if (!load(dir_, names, error)) lucent::error("world", "voxel model reload: {}", error);
    return true;
}

void VoxLibrary::insert(const std::string& name, VoxModel model) {
    models_[name] = std::move(model);
}

const VoxModel* VoxLibrary::find(const std::string& name) const {
    const auto it = models_.find(name);
    return it == models_.end() ? nullptr : &it->second;
}

std::vector<std::uint8_t> make_test_vox() {
    // Two voxels of two different colours in a 2x1x2 box: enough that a reader which drops the
    // palette offset, swaps an axis or loses a voxel produces a different answer.
    std::vector<std::uint8_t> out;
    put_id(out, "VOX ");
    put_u32(out, 150);

    std::vector<std::uint8_t> body;
    // SIZE
    put_id(body, "SIZE");
    put_u32(body, 12);
    put_u32(body, 0);
    put_u32(body, 2);
    put_u32(body, 1);
    put_u32(body, 2);
    // XYZI
    std::vector<std::uint8_t> xyzi;
    put_u32(xyzi, 2);
    for (const std::array<std::uint8_t, 4> v :
         {std::array<std::uint8_t, 4>{0, 0, 0, 1}, std::array<std::uint8_t, 4>{1, 0, 1, 2}}) {
        for (const std::uint8_t b : v) xyzi.push_back(b);
    }
    put_id(body, "XYZI");
    put_u32(body, static_cast<std::uint32_t>(xyzi.size()));
    put_u32(body, 0);
    body.insert(body.end(), xyzi.begin(), xyzi.end());
    // RGBA: index 1 is red, index 2 is green, everything else black.
    put_id(body, "RGBA");
    put_u32(body, 256 * 4);
    put_u32(body, 0);
    for (int i = 0; i < 256; ++i) {
        const bool red = i == 0, green = i == 1;   // chunk entry i is palette index i+1
        body.push_back(red ? 0xFF : 0x00);
        body.push_back(green ? 0xFF : 0x00);
        body.push_back(0x00);
        body.push_back(0xFF);
    }

    put_id(out, "MAIN");
    put_u32(out, 0);
    put_u32(out, static_cast<std::uint32_t>(body.size()));
    out.insert(out.end(), body.begin(), body.end());
    return out;
}

}  // namespace ffa::world
