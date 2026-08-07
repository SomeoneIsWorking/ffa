// Hand-designed replacement artwork for diorama objects.
//
// The game's own pictures are 16x16 tiles drawn from above. Standing one up gives a paper standee
// and extruding one needs a side face the picture does not contain — so where an object is meant to
// look like something rather than like a Game Boy tile, it gets artwork DRAWN FOR THIS CAMERA: seen
// from the front at the diorama's angle, shaded, at a resolution the camera can actually use.
//
// An object opts in by name (`art=` in data/diorama/shapes.txt) and everything else keeps using the
// game's pixels, so the two can coexist while the set is filled in.
//
// A name that does not resolve draws NOTHING from this system — the object falls back to the game's
// own tiles and the miss is reported by name. A silently missing asset would look like artwork that
// was drawn badly rather than artwork that was never found.
#pragma once

#include <cstdint>
#include <filesystem>
#include <map>
#include <string>
#include <vector>

namespace ffa::world {

// How many pixels of artwork one world cell is drawn at. An asset's own pixel size therefore states
// its FOOTPRINT: a 64x51 drawing is one cell wide and 0.8 cells tall, wherever it is placed. This is
// what stops a three-cell rock formation being one boulder stretched to three cells wide — it is
// three boulders — and what stops a wall's height growing with the length of the run it covers.
// tools/art/draw.py draws at this scale.
inline constexpr int kArtCellPixels = 64;

// Where one asset sits in the packed atlas, in normalised coordinates, plus its own pixel size —
// the aspect ratio is what decides how tall the object stands for a given footprint width.
struct ArtRect {
    float u0 = 0, v0 = 0, u1 = 0, v1 = 0;
    int width = 0, height = 0;
    float aspect() const { return width > 0 ? static_cast<float>(height) / width : 1.0f; }
};

class ArtAtlas {
 public:
    // Loads every named asset from `dir` as `<name>.png` and packs them into one RGBA atlas.
    // Missing or unreadable files are collected rather than aborting the load: one bad asset must
    // not take the whole room's artwork with it. Returns false only if the atlas could not be
    // built at all; `missing()` lists what did not resolve either way.
    bool load(const std::filesystem::path& dir, const std::vector<std::string>& names,
              std::string& error);

    // Re-reads if any loaded file's mtime moved, or if the requested set changed. Returns true when
    // the atlas changed, so the caller can re-upload.
    bool reload_if_changed(const std::vector<std::string>& names);

    const ArtRect* find(const std::string& name) const;

    const std::vector<std::uint32_t>& pixels() const { return pixels_; }
    int width() const { return width_; }
    int height() const { return height_; }
    bool empty() const { return pixels_.empty(); }
    int resolved() const { return static_cast<int>(rects_.size()); }
    const std::vector<std::string>& missing() const { return missing_; }

 private:
    std::map<std::string, ArtRect> rects_;
    std::vector<std::string> missing_;
    std::map<std::string, std::filesystem::file_time_type> mtimes_;
    std::vector<std::uint32_t> pixels_;
    std::filesystem::path dir_;
    int width_ = 0, height_ = 0;
};

}  // namespace ffa::world
