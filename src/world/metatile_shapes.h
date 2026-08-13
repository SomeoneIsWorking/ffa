// Hand-authored placement for the diorama: which of the game's pictures lie flat and which stand
// up, and what each standing object's footprint is.
//
// WHY THIS FILE EXISTS. The ROM knows two things bearing on a metatile's form: whether a walking
// object may enter it, and whether a flying one may pass over it. Two bits. A tree, a cliff and a
// house wall all block both; a table, a pot, a bush and a boulder all block only the first. There
// is no third bit and no shape table to recover, so the placement below is a judgement about what
// each picture depicts — authored, on purpose, and the only part of the diorama that is.
//
// WHY NOTHING IS EXTRUDED. An earlier version gave each metatile a box and painted a vertical face
// on it — the top-down art stretched down the side, or a palette gradient standing in for one. Both
// are fabrications: a Game Boy metatile is drawn from above and simply does not contain a picture
// of the object's side. Every knob for choosing WHICH fabrication to use (taper, gradient, face)
// was a way of choosing how to lie, and no setting of them was right.
//
// So the game's pictures are used unmodified, in one of two positions: FLAT on the ground, or
// STANDING UP. That is the HD-2D convention for a 2D game, and it is what the character sprites
// already do. No pixel is invented anywhere.
//
// Authoring NEVER changes collision. The ROM's passability remains the only thing the player is
// stopped by; this file decides what is drawn, nothing else.
#pragma once

#include <cstdint>
#include <filesystem>
#include <map>
#include <string>
#include <vector>

#include "world/rom_data.h"   // kMapCount — the authored key's map range is the ROM's

namespace ffa::world {

enum class Shape : std::uint8_t {
    kFlat,      // the picture lies on the ground: floor, paths, rugs, walkable decoration
    kUpright,   // the picture stands up, unmodified: walls, rocks, trees, furniture
    kCross,     // two upright copies at right angles, for something that must read from any angle
    kHidden,    // nothing is drawn — the cell's picture belongs to an object standing next to it

    // VOXELS. Each PIXEL of the game's own tile becomes a column of the given height, and every
    // face of that column — top and sides alike — samples that same pixel.
    //
    // This is the answer to the problem the rest of this file works around. A flat picture stood up
    // is a paper standee; an extruded box needs a side face the top-down artwork does not contain.
    // A solid-coloured voxel has neither problem: its side IS its colour, so nothing is invented and
    // nothing has to be hand-drawn, and the silhouette becomes the object's real pixel outline
    // rather than a rectangle. The same trick gen1recomp's `voxel_world` uses.
    kVoxel,

    // A HAND-WOVEN voxel model, from its own `.vox` file (world/vox_model.h). The one placement
    // where the shape is not derived from the game's artwork at all: some objects — a chair, a
    // signpost, a barrel — have a form a 16x16 picture seen from above simply does not state, and
    // for those the only honest options are to leave them as pixels or to sculpt them. `voxel`
    // stays the default because it invents nothing; `model` is the deliberate exception, and like
    // `flat`/`upright` it is AUTHORING, not reverse engineering.
    kModel,
};

// Which way a standing picture faces. A wall running left-to-right faces the camera; a wall running
// front-to-back faces sideways, and which of its two sides is the visible one depends on which side
// of it the room is. There is no correct default for that, so it is authored.
enum class Facing : std::uint8_t {
    kCamera,   // turns to the current camera in the terrain vertex shader
    kXPlus,    // faces +x — a wall down the room's LEFT edge
    kXMinus,   // faces -x — a wall down the room's RIGHT edge
    kAuto,     // faces the camera if wide, otherwise sideways away from the room
};

struct ShapeSpec {
    Shape shape = Shape::kFlat;
    Facing facing = Facing::kAuto;

    // Height of a standing picture, in cells. 0 means aspect-correct — one cell of artwork is one
    // cell tall, so the picture is neither stretched nor squashed. Any other value distorts it on
    // purpose, which is sometimes what a low wall wants.
    float height = 0.0f;

    float lift = 0.0f;    // base offset, for something that hangs
    float depth = 0.5f;   // where across the object's own depth the plane stands, 0 back .. 1 front

    // WHAT THIS CELL IS PART OF, and the reason placement is object-based rather than tile-based.
    //
    // A metatile is 16x16 px and almost nothing in the game is 16x16. A rock formation, a bed, a
    // counter, a stretch of wall each span several cells, and the game's own passability splits
    // them — the foot of a bed is walkable while its head is not. Standing each cell up separately
    // draws a row of sliced half-objects; standing the GROUP up draws the one picture it is.
    //
    // Cells whose group matches and which touch orthogonally are one object. An empty group means
    // the cell stands alone. A group spans DIFFERENT metatiles on purpose: a bed's head and foot
    // are different indices with different passability, and naming both `bed` is what makes them
    // one piece of furniture.
    std::string group;

    // An authored replacement picture for this object, by name, instead of the game's own tiles.


    // The hand-woven model this object is, by name: data/diorama/voxels/<name>.vox. Only meaningful
    // for kModel. An unresolved name draws the game's own pixels instead and is reported by name,
    // the same rule `art` follows.
    std::string model;

    // A model may provide the floor a character walks on. This does not alter ROM collision; it
    // only states that an authored shape such as stairs has a visible surface above y=0.
    bool walk_surface = false;

    // Which metatile's picture lies on the floor under this cell, or -1 for the cell's own.
    //
    // A cell drawn as an object still needs ground beneath it, and its OWN picture is a picture of
    // the object — so a woven pot ends up standing on a painted pot. Naming the room's floor tile
    // instead invents nothing: the artwork used is that metatile's own, taken from the live tilemap
    // where the room actually uses it. If the room contains no such cell, the miss is reported and
    // the cell falls back to its own picture rather than to a guess.
    int floor_metatile = -1;

    // Where a hand-woven model's SURFACE comes from. The shape is always the author's — no amount
    // of RE recovers what a bed looks like from the side — but the surface need not be.
    //
    //   tile  (the default, and the point of the whole thing) every voxel is coloured by the pixel
    //         of the GAME's own metatile directly above it, exactly as the `voxel` placement
    //         colours an extruded column. The model is then the game's object converted into
    //         voxels rather than a separate drawing that happens to sit in the same place: it is
    //         right on the DMG image, right on the coloured DX image, and it follows the tilemap,
    //         the palette and the VRAM bank the game is actually using this frame.
    //   game  the .vox's palette entries 1..4 mean the cell's colour indices 0..3. For a model
    //         whose shape does not line up with the tile's pixels and needs its shading authored.
    //   own   the colours in the .vox file, literally. For something the game has no colour for.
    enum class Paint : std::uint8_t { kTile, kGame, kOwn };
    Paint paint = Paint::kTile;

    // Which of the four colour indices a kVoxel cell RAISES, as a bit per index. The rest stay flat
    // and are the floor the object sits on — a boulder metatile is rock pixels over floor pixels,
    // and raising all sixteen-by-sixteen of them would give a solid block. Authored, because which
    // indices are the object is a fact about the picture, not about the ROM.
    std::uint8_t raise_mask = 0;

    std::string note;   // the authoring note, echoed in diagnostics so a bad entry is findable
    int line = 0;       // where in the file it was authored
};

// Authored placement, keyed by (map, metatile). A `*` map in the file means "every map", which is
// only correct where a metatile index means the same thing map-wide — the room BORDER indices do,
// and are authored that way.
class ShapeTable {
 public:
    // Parses the file. Returns false with `error` filled on ANY malformed line — an unknown shape
    // name or key is a hard error, never a skipped line, because a typo that silently drops an
    // entry looks exactly like a metatile that was never authored.
    bool load(const std::filesystem::path& path, std::string& error);

    // The same, from the text itself. `load` is this plus reading the file, so a table can be built
    // without touching the disk — which is what lets the mesh builder be tested against real
    // authored placements instead of against a hand-poked struct.
    bool load_text(std::string_view text, const std::string& source, std::string& error);

    // Re-reads the file if its mtime moved. Returns true if the table changed, so a caller can
    // rebuild. A file that has become malformed is REPORTED and the previous good table is kept —
    // a half-saved file must not silently blank the diorama.
    bool reload_if_changed();

    // Null when this metatile has no authored placement. Callers must fall back visibly.
    const ShapeSpec* find(int map, int metatile) const;

    bool loaded() const { return loaded_; }
    int entry_count() const { return static_cast<int>(entries_.size()); }
    const std::filesystem::path& path() const { return path_; }

    // Every distinct authored art name, so the renderer can say how many hand-designed assets an
    // Every hand-woven model named by any entry, for the loader.
    std::vector<std::string> model_names() const;

 private:
    std::map<std::pair<int, int>, ShapeSpec> entries_;   // map (-1 = any) -> metatile -> spec
    std::filesystem::path path_;
    std::filesystem::file_time_type mtime_{};
    bool loaded_ = false;
};

// Parses one line of the authored format, for tests and for the selftest. `map` is -1 for `*`.
// Returns false with `error` on anything malformed. `metatile` of -1 means the line was blank or a
// comment and produced no entry.
// `more_maps`, when given, receives the SECOND and later maps of a comma-separated key like
// `02,04,05,06 $28 voxel`. The 16 maps share only five metatile tables, so one index is one picture
// across every map in a tileset and the placement is genuinely the same decision; a `*` wildcard
// cannot say that, because it also covers the other four tilesets — which is exactly how issue #48
// stood 4049 cells of outdoor ground up as interior walls. Passing nullptr with a multi-map key is
// an ERROR rather than a silent truncation.
bool parse_shape_line(const std::string& line, int line_no, int& map, int& metatile,
                      ShapeSpec& spec, std::string& error,
                      std::vector<int>* more_maps = nullptr);

const char* shape_name(Shape s);
const char* facing_name(Facing f);

}  // namespace ffa::world
