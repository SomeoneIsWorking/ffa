#include "world/metatile_shapes.h"

#include <charconv>
#include <format>
#include <fstream>
#include <set>
#include <sstream>

#include "lucent/log.h"

namespace ffa::world {
namespace {

struct NamedShape { const char* name; Shape value; };
constexpr NamedShape kShapes[] = {
    {"flat", Shape::kFlat},
    {"upright", Shape::kUpright},
    {"cross", Shape::kCross},
    {"hidden", Shape::kHidden},
    {"voxel", Shape::kVoxel},
    {"model", Shape::kModel},
};

struct NamedFacing { const char* name; Facing value; };
constexpr NamedFacing kFacings[] = {
    {"auto", Facing::kAuto},
    {"camera", Facing::kCamera},
    {"x+", Facing::kXPlus},
    {"x-", Facing::kXMinus},
};

// Every accepted name, for an error message. A parser that rejects a typo without saying what it
// would have accepted just moves the guessing to the author.
template <typename T, std::size_t N>
std::string names_of(const T (&table)[N]) {
    std::string s;
    for (const auto& n : table) { if (!s.empty()) s += ", "; s += n.name; }
    return s;
}

bool parse_hex(std::string_view t, int& out) {
    if (!t.empty() && t.front() == '$') t.remove_prefix(1);
    if (t.empty()) return false;
    int v = 0;
    const auto r = std::from_chars(t.data(), t.data() + t.size(), v, 16);
    if (r.ec != std::errc{} || r.ptr != t.data() + t.size()) return false;
    out = v;
    return true;
}

bool parse_float(std::string_view t, float& out) {
    const auto r = std::from_chars(t.data(), t.data() + t.size(), out);
    return r.ec == std::errc{} && r.ptr == t.data() + t.size();
}

}  // namespace

const char* shape_name(Shape s) {
    for (const auto& n : kShapes) if (n.value == s) return n.name;
    return "?";
}

const char* facing_name(Facing f) {
    for (const auto& n : kFacings) if (n.value == f) return n.name;
    return "?";
}

bool parse_shape_line(const std::string& raw, int line_no, int& map, int& metatile,
                      ShapeSpec& spec, std::string& error, std::vector<int>* more_maps) {
    if (more_maps) more_maps->clear();
    metatile = -1;
    spec = ShapeSpec{};
    spec.line = line_no;

    // The note is everything after '#'. It is kept, not discarded: it is the only record of WHY a
    // metatile was placed the way it is, and it is echoed when that entry is implicated.
    std::string body = raw;
    if (const auto hash = body.find('#'); hash != std::string::npos) {
        spec.note = body.substr(hash + 1);
        while (!spec.note.empty() && spec.note.front() == ' ') spec.note.erase(0, 1);
        while (!spec.note.empty() && spec.note.back() == ' ') spec.note.pop_back();
        body = body.substr(0, hash);
    }

    std::istringstream in(body);
    std::string map_tok;
    if (!(in >> map_tok)) return true;   // blank or comment-only: no entry, not an error

    if (map_tok == "*") {
        map = -1;
    } else {
        // `02,04,05,06` — every map that shares one tileset, so the same picture gets the same
        // decision without a wildcard reaching into tilesets where the index means something else.
        std::vector<int> ids;
        for (std::size_t at = 0; at <= map_tok.size();) {
            const auto comma = map_tok.find(',', at);
            const std::string tok = map_tok.substr(at, comma == std::string::npos
                                                          ? std::string::npos : comma - at);
            int one = 0;
            if (tok.empty() || !parse_hex(tok, one) || one < 0 || one >= kMapCount) {
                error = std::format("line {}: '{}' is not a map — want '*', $00..${:02x}, or a "
                                    "comma-separated list of them", line_no, tok, kMapCount - 1);
                return false;
            }
            ids.push_back(one);
            if (comma == std::string::npos) break;
            at = comma + 1;
        }
        map = ids.front();
        if (ids.size() > 1) {
            if (!more_maps) {
                error = std::format("line {}: '{}' names {} maps but this caller cannot accept "
                                    "more than one — refusing rather than dropping {} of them",
                                    line_no, map_tok, ids.size(), ids.size() - 1);
                return false;
            }
            more_maps->assign(ids.begin() + 1, ids.end());
        }
    }

    std::string mt_tok;
    if (!(in >> mt_tok)) {
        error = std::format("line {}: map given but no metatile", line_no);
        return false;
    }
    if (!parse_hex(mt_tok, metatile) || metatile < 0 || metatile > 0xFF) {
        error = std::format("line {}: '{}' is not a metatile index ($00..$ff)", line_no, mt_tok);
        return false;
    }

    std::string shape_tok;
    if (!(in >> shape_tok)) {
        error = std::format("line {}: metatile ${:02x} has no placement — want one of: {}", line_no,
                            metatile, names_of(kShapes));
        return false;
    }
    bool found = false;
    for (const auto& n : kShapes) {
        if (shape_tok == n.name) { spec.shape = n.value; found = true; break; }
    }
    if (!found) {
        error = std::format("line {}: '{}' is not a placement — want one of: {}", line_no,
                            shape_tok, names_of(kShapes));
        return false;
    }

    std::string kv;
    while (in >> kv) {
        const auto eq = kv.find('=');
        if (eq == std::string::npos) {
            error = std::format("line {}: '{}' is not key=value", line_no, kv);
            return false;
        }
        const std::string key = kv.substr(0, eq);
        const std::string val = kv.substr(eq + 1);

        if (key == "paint") {
            if (val == "tile") {
                spec.paint = ShapeSpec::Paint::kTile;
            } else if (val == "game") {
                spec.paint = ShapeSpec::Paint::kGame;
            } else if (val == "own") {
                spec.paint = ShapeSpec::Paint::kOwn;
            } else {
                error = std::format(
                    "line {}: paint='{}' — want 'tile' (the game's own pixels, the default), "
                    "'game' (the cell's four colours, by index) or 'own' (the colours in the .vox)",
                    line_no, val);
                return false;
            }
            continue;
        }
        if (key == "floor") {
            int mt = 0;
            if (!parse_hex(val, mt) || mt < 0 || mt > 0xFF) {
                error = std::format("line {}: floor='{}' — want a metatile index like floor=$00",
                                    line_no, val);
                return false;
            }
            spec.floor_metatile = mt;
            continue;
        }
        if (key == "raise") {
            // A comma-separated list of colour indices, e.g. raise=1,2.
            spec.raise_mask = 0;
            std::size_t at = 0;
            while (at < val.size()) {
                const std::size_t comma = val.find(',', at);
                const std::string tok = val.substr(at, comma - at);
                if (tok.size() != 1 || tok[0] < '0' || tok[0] > '3') {
                    error = std::format(
                        "line {}: raise='{}' — want colour indices 0..3, e.g. raise=1,2", line_no,
                        val);
                    return false;
                }
                spec.raise_mask |= static_cast<std::uint8_t>(1u << (tok[0] - '0'));
                if (comma == std::string::npos) break;
                at = comma + 1;
            }
            continue;
        }
        if (key == "face") {
            bool ok = false;
            for (const auto& n : kFacings) if (val == n.name) { spec.facing = n.value; ok = true; }
            if (!ok) {
                error = std::format("line {}: face='{}' — want one of: {}", line_no, val,
                                    names_of(kFacings));
                return false;
            }
            continue;
        }
        // art= and ground= were the seam for hand-drawn replacement art. Removed: voxels of the
        // game's own pixels beat it, no asset ever shipped, and a key that parses but draws nothing
        // is worse than one that is rejected. They are named here so a stale shapes.txt gets a
        // useful error instead of "unknown key".
        if (key == "art" || key == "ground") {
            error = std::format("line {}: {}= was the hand-drawn-art seam and no longer exists — "
                                "use `voxel raise=` or `model model=` instead", line_no, key);
            return false;
        }
        if (key == "group" || key == "model") {
            if (val.empty()) {
                error = std::format("line {}: {}= is empty — omit the key instead", line_no, key);
                return false;
            }
            if (key == "group") spec.group = val;
            else spec.model = val;
            continue;
        }
        if (key == "surface") {
            if (spec.shape != Shape::kModel) {
                error = std::format("line {}: surface= only applies to a model", line_no);
                return false;
            }
            if (val != "walk") {
                error = std::format("line {}: surface='{}' — want surface=walk", line_no, val);
                return false;
            }
            spec.walk_surface = true;
            continue;
        }
        float* target = nullptr;
        if (key == "h") target = &spec.height;
        else if (key == "lift") target = &spec.lift;
        else if (key == "depth") target = &spec.depth;
        if (!target) {
            error = std::format(
                "line {}: unknown key '{}' — want h, lift, depth, face, raise, group, art, "
                "ground, model, floor, paint or surface",
                line_no,
                key);
            return false;
        }
        if (!parse_float(val, *target)) {
            error = std::format("line {}: {}='{}' is not a number", line_no, key, val);
            return false;
        }
    }

    if (spec.height < 0.0f) {
        error = std::format("line {}: h={} is negative — 0 means aspect-correct", line_no,
                            spec.height);
        return false;
    }
    if (spec.depth < 0.0f || spec.depth > 1.0f) {
        error = std::format("line {}: depth={} is outside 0..1 (back to front of the object)",
                            line_no, spec.depth);
        return false;
    }
    // A placement key that the placement ignores is nearly always a mistake about what the
    // placement does, and silently accepting it means the author tunes a number that changes
    // nothing and concludes the renderer is broken.
    if (spec.paint != ShapeSpec::Paint::kTile && spec.shape != Shape::kModel) {
        error = std::format("line {}: paint= on a '{}' cell, which has no model to paint",
                            line_no, shape_name(spec.shape));
        return false;
    }
    if (spec.shape == Shape::kModel && spec.model.empty()) {
        error = std::format(
            "line {}: a model cell needs model=<name>, naming a file in data/diorama/voxels",
            line_no);
        return false;
    }
    if (!spec.model.empty() && spec.shape != Shape::kModel) {
        error = std::format("line {}: model={} on a '{}' cell, which never draws a model — did you "
                            "mean the 'model' placement?",
                            line_no, spec.model, shape_name(spec.shape));
        return false;
    }
    if (spec.shape == Shape::kVoxel && spec.height <= 0.0f) {
        error = std::format("line {}: a voxel cell needs h= — how far its pixels stand up", line_no);
        return false;
    }
    if (spec.shape == Shape::kFlat && (spec.height != 0.0f || spec.facing != Facing::kAuto)) {
        error = std::format("line {}: a flat picture has no height or facing — did you mean "
                            "upright?", line_no);
        return false;
    }
    // A voxel cell that raises nothing draws a flat floor and looks like the placement did not
    // take, so it is rejected rather than silently doing nothing.
    if (spec.shape == Shape::kVoxel && spec.raise_mask == 0) {
        error = std::format("line {}: a voxel cell needs raise= naming which colour indices stand "
                            "up, e.g. raise=1,2", line_no);
        return false;
    }
    if (spec.shape != Shape::kVoxel && spec.raise_mask != 0) {
        error = std::format("line {}: raise= only applies to a voxel cell", line_no);
        return false;
    }
    return true;
}

bool ShapeTable::load(const std::filesystem::path& path, std::string& error) {
    std::ifstream in(path);
    if (!in) {
        // Refuse rather than come back empty: an unreadable table and a table of zero entries are
        // very different states, and "0 authored placements" from a missing file reads as "nothing
        // has been authored yet" when in fact the authoring exists and was not found.
        error = std::format("cannot read the authored placement table at {}", path.string());
        return false;
    }
    const std::string text{std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
    if (!load_text(text, path.filename().string(), error)) return false;
    path_ = path;
    std::error_code ec;
    mtime_ = std::filesystem::last_write_time(path, ec);
    return true;
}

bool ShapeTable::load_text(std::string_view text, const std::string& source, std::string& error) {
    std::istringstream in{std::string(text)};
    std::map<std::pair<int, int>, ShapeSpec> parsed;
    std::string line;
    int line_no = 0, duplicates = 0;
    while (std::getline(in, line)) {
        ++line_no;
        int map = 0, metatile = -1;
        ShapeSpec spec;
        std::vector<int> more_maps;
        if (!parse_shape_line(line, line_no, map, metatile, spec, error, &more_maps)) {
            error = std::format("{}: {}", source, error);
            return false;
        }
        if (metatile < 0) continue;
        std::vector<int> all_maps{map};
        all_maps.insert(all_maps.end(), more_maps.begin(), more_maps.end());
        for (const int one : all_maps) {
        const auto key = std::make_pair(one, metatile);
        if (const auto it = parsed.find(key); it != parsed.end()) {
            // Later wins, but say so — a duplicate is nearly always an editing mistake, and a
            // silently shadowed entry is a tuning session spent editing a line that does nothing.
            const std::string where = one < 0 ? std::string("*") : std::format("${:02x}", one);
            lucent::warn("world",
                         "placement table line {} re-authors map {} metatile ${:02x} (first at "
                         "line {}) — the later entry wins",
                         line_no, where, metatile, it->second.line);
            ++duplicates;
        }
        parsed[key] = spec;
        }
    }

    entries_ = std::move(parsed);
    loaded_ = true;

    int wildcard = 0;
    for (const auto& [key, spec] : entries_) if (key.first < 0) ++wildcard;
    lucent::info("world",
                 "authored placements: {} entries from {} ({} apply to every map, {} duplicate(s))",
                 entries_.size(), source, wildcard, duplicates);
    return true;
}

bool ShapeTable::reload_if_changed() {
    if (!loaded_) return false;
    std::error_code ec;
    const auto now = std::filesystem::last_write_time(path_, ec);
    if (ec || now == mtime_) return false;

    // Keep the old table if the new one does not parse. Editors write files non-atomically, so a
    // reload can catch a half-written file; blanking the diorama on every save would make the
    // hot-reload loop unusable exactly when it is being used.
    const auto previous = entries_;
    std::string error;
    if (!load(path_, error)) {
        lucent::error("world",
                      "placement table reload REJECTED, keeping the previous {} entries: {}",
                      previous.size(), error);
        entries_ = previous;
        mtime_ = now;   // do not retry the same broken content every frame
        return false;
    }
    return true;
}

const ShapeSpec* ShapeTable::find(int map, int metatile) const {
    if (const auto it = entries_.find({map, metatile}); it != entries_.end()) return &it->second;
    if (const auto it = entries_.find({-1, metatile}); it != entries_.end()) return &it->second;
    return nullptr;
}

std::vector<std::string> ShapeTable::model_names() const {
    std::set<std::string> unique;
    for (const auto& [key, spec] : entries_)
        if (!spec.model.empty()) unique.insert(spec.model);
    return {unique.begin(), unique.end()};
}


}  // namespace ffa::world
