#include "world/diorama_mesh.h"

#include <algorithm>
#include <cmath>
#include <format>
#include <string>

#include "lucent/log.h"
#include "world/room_patterns.h"
#include "world/room_prop_geometry.h"
#include "world/room_scene_geometry.h"
#include "world/terrain_facade_geometry.h"
#include "world/terrain_support_geometry.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {
namespace {

// A single shade step keeps standing pictures from washing into the floor behind them.
constexpr float kStandingShade = 0.94f;

// Gentle per-face model shade steps follow the key light; stronger steps crush Game Boy darks.
constexpr float kFaceFront = 0.96f; // +z, toward the camera
constexpr float kFaceBack  = 0.80f; // -z
constexpr float kFaceLeft  = 1.04f; // -x, the lit side — brightened, not just less dark
constexpr float kFaceRight = 0.86f; // +x

CellArt resolve_floor_art(int i, int want, int map, std::span<const std::uint8_t> room_tiles,
                          std::span<const Metatile> metatiles, std::span<const CellArt> art) {
    if (art.empty()) return {};
    if (want >= 0) {
        for (std::size_t k = 0; k < room_tiles.size() && k < art.size(); ++k) {
            if (room_tiles[k] == want) return art[k];
        }
        lucent::warn("world", "cell {} asks for floor=${:02x} and room lacks it", i, want);
    }
    const int cx = i % kRoomW, cy = i / kRoomW;
    int best_k = -1, best_dist = 1000;
    for (std::size_t k = 0; k < room_tiles.size() && k < art.size(); ++k) {
        if (classify_metatile(map, room_tiles[k]) == TerrainClass::kWalkableGround) {
            const int dist = std::abs(static_cast<int>(k % kRoomW) - cx) + std::abs(static_cast<int>(k / kRoomW) - cy);
            if (dist < best_dist) {
                best_dist = dist;
                best_k    = static_cast<int>(k);
            }
        }
    }
    if (best_k >= 0) return art[static_cast<std::size_t>(best_k)];
    for (std::size_t k = 0; k < room_tiles.size() && k < art.size(); ++k) {
        if (room_tiles[k] < metatiles.size() && metatiles[room_tiles[k]].renders_as_floor()) return art[k];
    }
    return i < static_cast<int>(art.size()) ? art[static_cast<std::size_t>(i)] : CellArt{};
}

} // namespace

float RoomMesh::walk_height_at(float x, float z) const {
    const std::optional<float> support = terrain_layout ? terrain_layout->support_height_at(x, z) : std::nullopt;
    const int px                       = static_cast<int>(std::floor(x * kVoxelsPerCell));
    const int pz                       = static_cast<int>(std::floor(z * kVoxelsPerCell));
    if (px < 0 || pz < 0 || px >= kSurfaceW || pz >= kSurfaceH) return support.value_or(0.0f);
    const float cached = walk_surface[static_cast<std::size_t>(pz) * kSurfaceW + px];
    return support ? std::max(cached, *support) : cached;
}

TerrainPoint RoomMesh::project_guest(float x, float z, bool on_vine) const {
    if (on_vine && terrain_layout) {
        if (const auto climb = terrain_layout->project_climb(x, z)) return *climb;
    }
    if (terrain_layout) {
        if (const auto support = terrain_layout->project_support(x, z)) {
            TerrainPoint projected = *support;
            projected.y            = std::max(projected.y, walk_height_at(x, z));
            return projected;
        }
    }
    return {.x = x, .y = walk_height_at(x, z), .z = z, .climbing = false};
}

RoomMesh build_room_mesh(std::span<const std::uint8_t> room_tiles, std::span<const Metatile> metatiles,
                         std::span<const CellArt> art, const ShapeTable* shapes, int map,
                         std::span<const std::uint8_t> tile_pixels, float ambient_occlusion, const VoxLibrary* models,
                         std::span<const float> bg_palette_rgb, const RoomScene* room_scene,
                         const TerrainLayout* terrain_layout) {
    RoomMesh mesh;
    if (room_tiles.size() < kRoomW * kRoomH) {
        lucent::error("world", "room has {} cells, expected {} — no mesh built", room_tiles.size(), kRoomW * kRoomH);
        return mesh;
    }
    if (terrain_layout != nullptr) mesh.terrain_layout = *terrain_layout;
    const bool have_art = art.size() >= kRoomW * kRoomH;
    if (!have_art) {
        lucent::error("world",
                      "no resolved cell art for this room ({} of {} cells) — the diorama will be "
                      "UNTEXTURED, not wrong-textured",
                      art.size(), kRoomW * kRoomH);
    }
    const auto art_at    = [&](int i) { return have_art ? art[static_cast<std::size_t>(i)] : CellArt{}; };
    const auto floor_art = [&](int i) {
        return resolve_floor_art(i, mesh.cells[static_cast<std::size_t>(i)].spec.floor_metatile, map, room_tiles,
                                 metatiles, art);
    };

    // Pass one: what each cell's authored placement is. A metatile with no entry lies FLAT and is
    // counted — flat is the only fallback that invents nothing, and a cell that should have been
    // standing is then visibly missing rather than quietly guessed into a box.
    for (int i = 0; i < kRoomW * kRoomH; ++i) {
        const std::uint8_t mt = room_tiles[i];
        CellInfo info;
        info.metatile                  = mt;
        const RoomPlacement* placement = room_scene ? room_scene->find(i % kRoomW, i / kRoomW, mt) : nullptr;
        const ShapeSpec* spec =
            room_scene ? (placement ? &placement->spec : nullptr) : (shapes ? shapes->find(map, mt) : nullptr);
        if (spec) {
            info.spec     = *spec;
            info.authored = true;
        } else {
            info.spec     = ShapeSpec{}; // flat
            info.authored = false;
        }
        if (room_scene && room_scene->surfaces[static_cast<std::size_t>(i)]) {
            info.surface = room_scene->surfaces[static_cast<std::size_t>(i)];
        }
        if (terrain_layout != nullptr) {
            std::optional<float> level = terrain_layout->cell_level(i % kRoomW, i / kRoomW);
            for (const TerrainSupport& support : terrain_layout->supports()) {
                if (!terrain_support_owns_cell(support, i % kRoomW, i / kRoomW)) continue;
                level = level ? std::max(*level, support.level) : support.level;
            }
            if (level) {
                info.spec.level = *level;
                info.authored   = true;
            } else if (terrain_layout->owns_all_cell_levels()) {
                info.spec.shape = Shape::kHidden;
                info.spec.group.clear();
                info.authored = true;
            }
            if (const TerrainFacade* facade = terrain_layout->facade_at_source_cell(i % kRoomW, i / kRoomW)) {
                // The facade record owns this source art as one multi-row face. Leaving the pattern
                // synthesizer's independent upright placement active would draw the old wrong wall
                // on top of it. The horizontal support remains, using explicitly named ground art.
                info.spec.shape = level ? Shape::kFlat : Shape::kHidden;
                info.spec.group.clear();
                info.spec.floor_metatile = facade->floor_metatile;
                info.authored            = true;
            }
        }
        // The ROM's own answer, kept per cell for the tuning report. It never decides the drawing:
        // it is two bits and cannot tell a tree from a cliff, which is why placement is authored.
        if (mt < metatiles.size()) {
            const Metatile& m = metatiles[mt];
            info.rom_class    = m.renders_as_floor() ? RomClass::kWalkable
                                : m.swimmable()      ? RomClass::kWater
                                : m.low_obstacle()   ? RomClass::kBlocksLandOnly
                                                     : RomClass::kBlocksLandAndAir;
        } else {
            info.rom_class = RomClass::kUndefined;
        }
        mesh.cells[i] = info;
    }

    // Pass two: group cells into OBJECTS. Orthogonally adjacent cells whose authored group matches
    // are one thing — one rock formation, one bed, one run of wall — and stand up as a single
    // picture. A cell with no group is its own object.
    std::array<int, kRoomW * kRoomH> component{};
    component.fill(-1);
    int component_count = 0;
    {
        std::vector<int> stack;
        for (int start = 0; start < kRoomW * kRoomH; ++start) {
            if (component[start] >= 0) continue;
            const std::string& group = mesh.cells[start].spec.group;
            const int id             = component_count++;
            component[start]         = id;
            if (group.empty()) continue; // ungrouped cells never merge
            stack.assign(1, start);
            while (!stack.empty()) {
                const int at = stack.back();
                stack.pop_back();
                const int ax = at % kRoomW, ay = at / kRoomW;
                const int steps[4][2] = {{0, 1}, {0, -1}, {-1, 0}, {1, 0}};
                for (const auto& d : steps) {
                    const int nx = ax + d[0], ny = ay + d[1];
                    if (nx < 0 || ny < 0 || nx >= kRoomW || ny >= kRoomH) continue;
                    const int ni = ny * kRoomW + nx;
                    if (component[ni] >= 0) continue;
                    if (mesh.cells[ni].spec.group != group) continue;
                    component[ni] = id;
                    stack.push_back(ni);
                }
            }
        }
    }
    for (int i = 0; i < kRoomW * kRoomH; ++i) mesh.cells[i].object = component[i];

    // Which cells stand up, so ambient occlusion can darken the ground beside them.
    const auto stands = [&](int cx, int cy) {
        if (cx < 0 || cy < 0 || cx >= kRoomW || cy >= kRoomH) return false;
        const Shape s = mesh.cells[cy * kRoomW + cx].spec.shape;
        return s == Shape::kUpright || s == Shape::kCross;
    };

    std::array<CellArt, kRoomW * kRoomH> ground_art{};
    std::array<CellArt, kRoomW * kRoomH> terrain_cap_art{};
    std::array<TerrainShadeGrid, kRoomW * kRoomH> ground_shading{};
    for (int i = 0; i < kRoomW * kRoomH; ++i) {
        const Shape shape      = mesh.cells[i].spec.shape;
        const bool needs_floor = shape == Shape::kModel || shape == Shape::kUpright || shape == Shape::kCross ||
                                 (shape == Shape::kFlat && mesh.cells[i].spec.floor_metatile >= 0);
        ground_art[static_cast<std::size_t>(i)] = needs_floor ? floor_art(i) : art_at(i);
        // A support cap is horizontal ground even when its clipped polygon crosses a source wall
        // or vine cell. Keep that replacement local to the cap; the level-zero room picture must
        // retain wall/vine art when no support owns it.
        terrain_cap_art[static_cast<std::size_t>(i)] = floor_art(i);
    }
    TerrainShadeGrid unshaded;
    unshaded.fill(1.0f);

    mesh.vertices.reserve(kRoomW * kRoomH * 40);
    int model_requests = 0, model_drawn = 0, model_faces = 0;

    apply_manual_levels(mesh);

    // A model's occupied columns are the only defensible elevated floor: the exact geometry that
    // renders the stairs. An author must opt in, so a chest does not become walkable by accident.
    const auto record_walk_surface = [&](const VoxModel& m, float x0, float z0, int cells_w, int cells_h,
                                         const ShapeSpec& spec) {
        if (!spec.walk_surface) return;
        constexpr float kV  = 1.0f / kVoxelsPerCell;
        const float scale_y = spec.height > 0.0f ? spec.height / m.cells_y() : 1.0f;
        const float width   = spec.model_width > 0.0f ? spec.model_width : m.cells_x();
        const float depth   = spec.model_depth > 0.0f ? spec.model_depth : m.cells_z();
        const float voxel_x = width / m.size_x;
        const float voxel_z = depth / m.size_y;
        const float ox      = x0 + (static_cast<float>(cells_w) - width) * 0.5f + spec.offset_x;
        const float oz      = z0 + (static_cast<float>(cells_h) - depth) * 0.5f + spec.offset_z;
        for (const auto& v : m.voxels) {
            const int px = static_cast<int>(std::floor((ox + v.x * voxel_x) * kVoxelsPerCell));
            const int pz = static_cast<int>(std::floor((oz + (m.size_y - 1 - v.y) * voxel_z) * kVoxelsPerCell));
            if (px < 0 || pz < 0 || px >= RoomMesh::kSurfaceW || pz >= RoomMesh::kSurfaceH) continue;
            const float top = spec.lift + (v.z + 1) * kV * scale_y;
            float& at       = mesh.walk_surface[static_cast<std::size_t>(pz) * RoomMesh::kSurfaceW + px];
            at              = std::max(at, top);
        }
    };

    // ── the ground ──────────────────────────────────────────────────────────────────────────────
    // Every cell's picture lies flat, including under a standing object: the game draws the object
    // together with the floor it sits on, so the same picture on the ground is what keeps the room
    // reading correctly from above. A hidden cell is the exception — its picture belongs to the
    // object standing next to it and drawing it twice would double the object.
    for (int cy = 0; cy < kRoomH; ++cy) {
        for (int cx = 0; cx < kRoomW; ++cx) {
            const int i          = cy * kRoomW + cx;
            const CellInfo& cell = mesh.cells[i];
            const bool support_owns_ground =
                terrain_layout != nullptr && std::ranges::any_of(terrain_layout->supports(), [&](const auto& support) {
                    return support.level == cell.spec.level && terrain_support_owns_cell(support, cx, cy);
                });

            // Ambient occlusion at the cell's nine corner points: a corner darkens by the fraction
            // of the cells touching it that have something standing on them. This is the contact
            // shadow that stops a standing picture looking pasted over the floor.
            std::array<float, 9> ao{};
            for (int jz = 0; jz < 3; ++jz) {
                for (int jx = 0; jx < 3; ++jx) {
                    const int xs = (jx == 0) ? -1 : (jx == 2 ? 1 : 0);
                    const int zs = (jz == 0) ? -1 : (jz == 2 ? 1 : 0);
                    int touching = 0, raised = 0;
                    for (int dx : {0, xs}) {
                        for (int dz : {0, zs}) {
                            ++touching;
                            if (stands(cx + dx, cy + dz)) ++raised;
                            if (dz == 0 && zs == 0) break;
                        }
                        if (dx == 0 && xs == 0) break;
                    }
                    ao[jz * 3 + jx] = 1.0f - ambient_occlusion * static_cast<float>(raised) / touching;
                }
            }
            ground_shading[static_cast<std::size_t>(i)] = ao;
            // Authored supports are elevated layers, not cuts through the world's level-zero
            // presentation plane. Their source cells still contribute ground beneath the clipped
            // cap; without this layer, the part outside a concave outline reveals the clear colour
            // instead of the lower terrain that support_height_at correctly reports as level zero.
            if (support_owns_ground) {
                append_cell_ground(mesh.vertices, cx, cy, 0.0f, ground_art[static_cast<std::size_t>(i)], ao);
            }
            if (cell.spec.shape == Shape::kHidden) continue;

            const float x0 = static_cast<float>(cx), z0 = static_cast<float>(cy);

            // A HAND-WOVEN MODEL, from its own .vox file. Unlike every other placement this one
            // does not come from the game's artwork at all, which is why it is opt-in per metatile
            // and why an unresolved name falls back to the game's pixels rather than to nothing.
            if (cell.spec.shape == Shape::kModel) {
                ShapeSpec placed_spec = cell.spec;
                placed_spec.lift += cell.spec.level;
                const VoxModel* m = models ? models->find(cell.spec.model) : nullptr;
                if (!m) {
                    ++model_requests;
                    // Named and not found. Reported once per cell with the name, and the cell's own
                    // tile is laid flat so the room still reads — a blank square would look like a
                    // hole in the floor rather than like a missing file.
                    lucent::warn("world",
                                 "cell ({},{}) metatile ${:02x} wants model '{}' and it did not "
                                 "load — the game's own tile is lying flat there instead",
                                 cx, cy, cell.metatile, cell.spec.model);
                    if (!support_owns_ground) {
                        append_profiled_cell_ground(mesh.vertices, cx, cy, cell.spec.level, cell.surface, art_at(i),
                                                    unshaded);
                    }
                    continue;
                }
                // The floor the model stands on is still the room's, and EVERY cell of the group
                // draws its own. Laying the cell's tile down preserves the original floor under
                // the authored object; skipping it left a hole the clear colour showed
                // through, which reads as a hole in the world rather than as an object.
                if (!support_owns_ground) {
                    append_profiled_cell_ground(mesh.vertices, cx, cy, cell.spec.level, cell.surface,
                                                ground_art[static_cast<std::size_t>(i)], ao);
                }

                // One model per OBJECT. Grouped cells share a component, and only the first of them
                // in scan order emits — the rest have already contributed their floor. Emitting per
                // cell instead would stack a whole bed on each half of the bed.
                const int id = component[i];
                int min_x = cx, max_x = cx, min_y = cy, max_y = cy, first = i;
                if (!cell.spec.group.empty()) {
                    min_x = kRoomW;
                    max_x = -1;
                    min_y = kRoomH;
                    max_y = -1;
                    first = -1;
                    for (int k = 0; k < kRoomW * kRoomH; ++k) {
                        if (component[k] != id) continue;
                        if (first < 0) first = k;
                        min_x = std::min(min_x, k % kRoomW);
                        max_x = std::max(max_x, k % kRoomW);
                        min_y = std::min(min_y, k / kRoomW);
                        max_y = std::max(max_y, k / kRoomW);
                    }
                }
                if (first != i) continue; // another cell of this object emits it
                ++model_requests;
                // The cell's own four colours, for a model that asked to be drawn in them. Which of
                // the cell's four sub-tiles supplies the palette: the first, because a metatile's
                // quadrants share a palette in every room seen so far, and a cell where they did
                // not would be a cell drawn in two palettes at once.
                const int fw = max_x - min_x + 1, fh = max_y - min_y + 1;

                if (cell.spec.paint == ShapeSpec::Paint::kTile || cell.spec.paint == ShapeSpec::Paint::kFront) {
                    // The game's own pixels on a hand-woven shape. Top-view painting samples the
                    // pixel above each voxel column. Front-view painting samples the grouped room
                    // artwork by model x and height, for source art that is already a facade. Both
                    // only colour voxels that the model contains; neither creates geometry.
                    if (tile_pixels.empty() || !have_art) {
                        lucent::error("world",
                                      "model '{}' is painted from the game's artwork and neither the "
                                      "tile pixels nor resolved cell art were given — NOTHING is "
                                      "drawn for it",
                                      cell.spec.model);
                        continue;
                    }
                    record_walk_surface(*m, static_cast<float>(min_x), static_cast<float>(min_y), fw, fh, placed_spec);
                    int unpainted = 0;
                    CellArt top_art{};
                    bool have_top_art = false;
                    if (cell.spec.top_metatile >= 0) {
                        for (int k = 0; k < kRoomW * kRoomH; ++k) {
                            if (room_tiles[k] != cell.spec.top_metatile) continue;
                            top_art      = art_at(k);
                            have_top_art = true;
                            break;
                        }
                        if (!have_top_art) {
                            lucent::warn("world",
                                         "model '{}' asks for top=${:02x}, absent from this room — "
                                         "its upward faces keep the facade paint",
                                         cell.spec.model, cell.spec.top_metatile);
                        }
                    }
                    const auto painter = [&](int px, int pz, int py, ModelPaintSurface surface, ModelTexel& out) {
                        if (cell.spec.paint == ShapeSpec::Paint::kFront) {
                            if (surface == ModelPaintSurface::kTop && have_top_art) {
                                const auto wrap = [](int value) {
                                    const int remainder = value % kVoxelsPerCell;
                                    return remainder < 0 ? remainder + kVoxelsPerCell : remainder;
                                };
                                out = texel_of(top_art, wrap(px), wrap(pz));
                                return true;
                            }
                            if (px < 0 || px >= fw * kVoxelsPerCell || py < 0 || py >= m->size_z) { return false; }
                            const int art_height = fh * kVoxelsPerCell;
                            const int source_y =
                                std::clamp(art_height - 1 - ((py * art_height) / m->size_z), 0, art_height - 1);
                            int source_x = px;
                            if (cell.spec.top_metatile >= 0 &&
                                (surface == ModelPaintSurface::kLeft || surface == ModelPaintSurface::kRight)) {
                                const int art_width = fw * kVoxelsPerCell;
                                source_x            = pz % art_width;
                                if (source_x < 0) source_x += art_width;
                            }
                            if (source_x < 0 || source_x >= fw * kVoxelsPerCell) return false;
                            const int ccx = min_x + source_x / kVoxelsPerCell;
                            const int ccy = min_y + source_y / kVoxelsPerCell;
                            out           = texel_of(art_at(ccy * kRoomW + ccx), source_x % kVoxelsPerCell,
                                                     source_y % kVoxelsPerCell);
                            return true;
                        }
                        if (px < 0 || pz < 0) return false;
                        const int ccx = min_x + px / kVoxelsPerCell;
                        const int ccy = min_y + pz / kVoxelsPerCell;
                        if (ccx > max_x || ccy > max_y) return false;
                        out = texel_of(art_at(ccy * kRoomW + ccx), px % kVoxelsPerCell, pz % kVoxelsPerCell);
                        return true;
                    };
                    const int emitted =
                        emit_textured_vox_model(mesh.vertices, *m, static_cast<float>(min_x), static_cast<float>(min_y),
                                                fw, fh, placed_spec, painter, unpainted);
                    model_faces += emitted;
                    if (emitted > 0) ++model_drawn;
                    if (unpainted > 0) {
                        // Missing surface coverage. Reported rather than filled with a borrowed
                        // pixel: painting it with the nearest edge pixel would hide a mismatch
                        // between explicit model placement and its authored artwork source.
                        lucent::warn("world",
                                     "model '{}' has {} surface voxel(s) outside the authored "
                                     "artwork coverage of its {}x{} cell footprint — those voxels "
                                     "were left out",
                                     cell.spec.model, unpainted, fw, fh);
                    }
                    continue;
                }

                record_walk_surface(*m, static_cast<float>(min_x), static_cast<float>(min_y), fw, fh, placed_spec);
                const float* game_colours = nullptr;
                float resolved[12];
                if (cell.spec.paint == ShapeSpec::Paint::kGame) {
                    if (bg_palette_rgb.size() >= 32 * 3) {
                        const int pal = art_at(i).sub[0].palette & 7;
                        for (int k = 0; k < 12; ++k) resolved[k] = bg_palette_rgb[pal * 12 + k];
                        game_colours = resolved;
                    } else {
                        lucent::error("world",
                                      "cell ({},{}) asked for paint=game and no palette was given "
                                      "to the mesh builder — it is drawn in the .vox's own colours, "
                                      "which is NOT what was authored",
                                      cx, cy);
                    }
                }
                int out_of_range = 0;
                const int emitted =
                    emit_coloured_vox_model(mesh.model_vertices, *m, static_cast<float>(min_x),
                                            static_cast<float>(min_y), fw, fh, placed_spec, game_colours, out_of_range);
                model_faces += emitted;
                if (emitted > 0) ++model_drawn;
                if (out_of_range > 0) {
                    lucent::warn("world",
                                 "model '{}' has {} voxel(s) whose colour is outside the four the "
                                 "game's palette can supply — paint=game draws entries 1..4 only, "
                                 "and those voxels were left out",
                                 cell.spec.model, out_of_range);
                }
                continue;
            }

            // Hand-designed ground, if this cell asked for some. A floor drawn for this camera is
            // the largest single surface in the room, so leaving it as 16x16 tiles under hand-drawn
            // walls is the most visible mismatch there is. One asset covers one cell.
            // (The hand-drawn ground-art path was removed with the art pipeline.)

            const float ground_y = cell.spec.level + (cell.spec.shape == Shape::kFlat ? cell.spec.lift : 0.0f);
            if (!support_owns_ground) {
                append_profiled_cell_ground(mesh.vertices, cx, cy, ground_y, cell.surface,
                                            ground_art[static_cast<std::size_t>(i)], ao);
            }
        }
    }

    if (terrain_layout != nullptr && have_art) {
        for (const TerrainSupport& support : terrain_layout->supports()) {
            const TerrainSupportGeometryStats stats =
                append_terrain_support_cap(mesh.vertices, support, terrain_cap_art, ground_shading);
            ++mesh.terrain_supports;
            mesh.terrain_support_triangles += stats.triangles;
            mesh.terrain_support_vertices += stats.vertices;
            mesh.terrain_support_projected_area += stats.projected_area;
            if (!stats.complete_room_art || !stats.complete_shading || stats.triangles == 0) {
                lucent::error("world", "terrain support '{}' emitted no complete cap", support.name);
            }
        }
        const TerrainSupportSkirtStats skirts =
            append_terrain_support_skirts(mesh.vertices, *terrain_layout, room_tiles, art, kStandingShade);
        mesh.terrain_support_skirt_edges    = skirts.edges;
        mesh.terrain_support_skirt_vertices = skirts.vertices;
        if (skirts.local_wall_art > 0) {
            lucent::debug("render", "terrain support closure: {} support(s) use nearest local cliff art",
                          skirts.local_wall_art);
        }
        if (skirts.missing_wall_art > 0) {
            lucent::error("world", "terrain support closure: {} missing wall-art support(s)", skirts.missing_wall_art);
        }
    }

    const PropGeometryStats prop_stats = append_room_props(mesh, room_tiles, art, models, bg_palette_rgb, room_scene);
    model_requests += prop_stats.model_requests;
    model_drawn += prop_stats.model_drawn;
    model_faces += prop_stats.model_faces;

    // ── the standing pictures, one per OBJECT ───────────────────────────────────────────────────
    // A rectangular object stands as ONE plane carrying its whole picture. A ragged one cannot:
    // its bounding box would take in cells belonging to something else and stand those up as part
    // of it. Those are split into maximal horizontal RUNS instead — a rock formation three cells
    // wide is one three-cell picture, not three separate ones — which is the largest piece of the
    // object that is guaranteed to be entirely its own.
    int ragged = 0, standing_objects = 0;
    for (int id = 0; id < component_count; ++id) {
        int min_x = kRoomW, min_y = kRoomH, max_x = -1, max_y = -1, cells = 0, first = -1;
        for (int i = 0; i < kRoomW * kRoomH; ++i) {
            if (component[i] != id) continue;
            const Shape sh = mesh.cells[i].spec.shape;
            if (sh != Shape::kUpright && sh != Shape::kCross) {
                cells = 0;
                break;
            }
            min_x = std::min(min_x, i % kRoomW);
            max_x = std::max(max_x, i % kRoomW);
            min_y = std::min(min_y, i / kRoomW);
            max_y = std::max(max_y, i / kRoomW);
            if (first < 0) first = i;
            ++cells;
        }
        if (cells == 0) continue;
        ++standing_objects;

        const int cols = max_x - min_x + 1, rows = max_y - min_y + 1;
        // From a cell that is actually IN the object. The bounding box's own corner need not be:
        // an L-shaped rock formation's corner cell is floor, and reading the spec from there gave
        // every ragged object the floor's placement instead of its own.
        const ShapeSpec& s     = mesh.cells[first].spec;
        const bool rectangular = cells == cols * rows;
        if (!rectangular) ++ragged;

        // Which way this object faces. `auto` reads it off the footprint: a run that is wider than
        // it is deep is a thing seen from the front, and a run that is deeper than it is wide is a
        // thing seen from the side — with the visible side being the one the room is on.
        Facing facing = s.facing;
        if (facing == Facing::kAuto) {
            if (cols >= rows) facing = Facing::kCamera;
            else facing = (min_x < kRoomW / 2) ? Facing::kXPlus : Facing::kXMinus;
        }

        const auto emit = [&](int bx, int by, int bw, int bh) {
            // The block of artwork, laid out in the order the plane reads it: left-to-right across
            // the plane, top-to-bottom down it.
            const bool sideways = facing == Facing::kXPlus || facing == Facing::kXMinus;
            const int pcols     = sideways ? bh : bw;
            const int prows     = sideways ? bw : bh;
            std::vector<CellArt> block(static_cast<std::size_t>(pcols) * prows);
            for (int r = 0; r < bh; ++r) {
                for (int c = 0; c < bw; ++c) {
                    const int i = (by + r) * kRoomW + bx + c;
                    // Sideways, the plane runs along z, and for a wall facing +x the near end (+z)
                    // is on the plane's right; facing -x it is on the left.
                    const int pc = sideways ? (facing == Facing::kXPlus ? r : bh - 1 - r) : c;
                    const int pr = sideways ? c : r;
                    block[static_cast<std::size_t>(pr) * pcols + pc] = art_at(i);
                }
            }

            // Aspect-correct by default: one cell of artwork is one cell tall, so the picture is
            // neither stretched nor squashed. h= overrides it, per cell-row of artwork.
            const float height = (s.height > 0.0f ? s.height : 1.0f) * prows;
            const float span   = static_cast<float>(pcols);
            const float up[3]  = {0.0f, height, 0.0f};

            if (sideways) {
                // The plane lies along z at a chosen depth across the object's width.
                const float px   = bx + s.depth * bw;
                const float z_lo = static_cast<float>(by), z_hi = static_cast<float>(by + bh);
                const bool plus      = facing == Facing::kXPlus;
                const float base[3]  = {px, s.lift, plus ? z_lo : z_hi};
                const float right[3] = {0.0f, 0.0f, plus ? (z_hi - z_lo) : (z_lo - z_hi)};
                const float n[3]     = {plus ? 1.0f : -1.0f, 0.0f, 0.0f};
                push_standing_art(mesh.vertices, base, right, up, n, block.data(), pcols, prows, kStandingShade);
                return;
            }

            const float pz = by + s.depth * bh;
            if (s.shape == Shape::kUpright) {
                const bool reverse   = facing == Facing::kZMinus;
                const float base[3]  = {reverse ? static_cast<float>(bx + bw) : static_cast<float>(bx), s.lift, pz};
                const float right[3] = {reverse ? -span : span, 0.0f, 0.0f};
                const float n[3]     = {0.0f, 0.0f, reverse ? -1.0f : 1.0f};
                push_standing_art(mesh.vertices, base, right, up, n, block.data(), pcols, prows, kStandingShade,
                                  facing == Facing::kCamera);
            } else {
                // Two planes at right angles, each turned 45 degrees off the camera axis, so the
                // object keeps a silhouette from any direction the camera could take.
                constexpr float kQuarter = 3.14159265f * 0.25f;
                const float cxm = bx + bw * 0.5f, czm = pz;
                for (const float yaw : {kQuarter, -kQuarter}) {
                    const float sn = std::sin(yaw), cs = std::cos(yaw);
                    const float half     = span * 0.5f;
                    const float base[3]  = {cxm - half * cs, s.lift, czm - half * sn};
                    const float right[3] = {span * cs, 0.0f, span * sn};
                    const float n[3]     = {-sn, 0.0f, cs};
                    push_standing_art(mesh.vertices, base, right, up, n, block.data(), pcols, prows, kStandingShade);
                }
            }
        };

        if (rectangular) {
            emit(min_x, min_y, cols, rows);
        } else {
            for (int cy = min_y; cy <= max_y; ++cy) {
                int run_start = -1;
                for (int cx = min_x; cx <= max_x + 1; ++cx) {
                    const bool mine = cx <= max_x && component[cy * kRoomW + cx] == id;
                    if (mine && run_start < 0) run_start = cx;
                    if (!mine && run_start >= 0) {
                        emit(run_start, cy, cx - run_start, 1);
                        run_start = -1;
                    }
                }
            }
        }
    }

    // Authored terrain facades consume rectangular strips of the original 2D room picture and
    // place each strip once between its real lower and upper elevations. This is the cliff-volume
    // owner; neither per-metatile classification nor the actor mapper has another height rule.
    if (terrain_layout != nullptr && have_art) {
        const TerrainFacadeGeometryStats terrain =
            append_terrain_facades(mesh.vertices, *terrain_layout, art, kStandingShade);
        standing_objects += terrain.facades + terrain.backdrops;
        mesh.terrain_backdrops                = terrain.backdrops;
        mesh.terrain_backdrop_cells           = terrain.backdrop_cells;
        mesh.terrain_facades                  = terrain.facades;
        mesh.terrain_facade_segments          = terrain.segments;
        mesh.terrain_facade_source_cells      = terrain.source_cells;
        mesh.terrain_facade_vertices          = terrain.vertices;
        mesh.terrain_diagonal_facade_segments = terrain.diagonal_segments;
    }

    append_manual_scene_finishes(mesh, art, kStandingShade);

    int authored = 0, profiled = 0;
    for (const auto& cell : mesh.cells) {
        authored += cell.authored;
        profiled += cell.surface && cell.surface->cliff;
    }
    mesh.authored_cells   = authored;
    mesh.unauthored_cells = kRoomW * kRoomH - authored;
    mesh.profiled_cells   = profiled;
    mesh.standing_objects = standing_objects;
    mesh.model_requests   = model_requests;
    mesh.model_drawn      = model_drawn;
    mesh.model_faces      = model_faces;
    if (model_requests > 0) {
        if (model_drawn == model_requests) {
            // Connected-world streaming builds up to 25 chunks at once. A success line from this
            // per-room primitive turns one topology refresh into dozens of normal-run messages;
            // the connected-world owner prints the aggregate denominator after the batch.
            lucent::debug("world", "{} hand-woven model(s) drawn, {} face(s)", model_drawn, model_faces);
        } else {
            lucent::warn("world",
                         "{} of {} hand-woven model(s) drawn ({} face(s)); the rest were named and "
                         "did not load, and are lying flat as the game's own tiles",
                         model_drawn, model_requests, model_faces);
        }
    }
    // Requested but not drawn means the artwork was named and not found. Those objects fell back
    // to the game's own tiles, which looks like badly drawn art rather than missing art unless it
    // is said out loud.
    if (ragged > 0) {
        lucent::debug("world",
                      "{} standing object(s) are not a rectangle, so each was stood up as one plane "
                      "per horizontal run rather than as a single picture",
                      ragged);
    }
    if (mesh.unauthored_cells == 0) {
        lucent::debug("world", "room mesh: {} vertices, all {} cells authored, {} standing object(s)",
                      mesh.vertices.size(), kRoomW * kRoomH, standing_objects);
    } else {
        // The denominator, always. "Some cells are unauthored" with no count says nothing, and a
        // room that is 78/80 authored must not read like one that is 2/80.
        const bool pattern_fallback = room_scene != nullptr && room_scene->source == RoomScene::Source::kPattern;
        const auto report_summary   = [&] {
            if (pattern_fallback) {
                lucent::debug("world",
                              "pattern room mesh: {} vertices, {} of {} cells matched, {} standing object(s); {} "
                              "unmatched cell(s) retain source artwork, {} terrain-profiled",
                              mesh.vertices.size(), authored, kRoomW * kRoomH, standing_objects, mesh.unauthored_cells,
                              mesh.profiled_cells);
            } else {
                lucent::warn("world",
                             "room mesh: {} vertices, {} of {} cells authored, {} standing object(s); {} "
                             "cell(s) have no authored placement, {} terrain-profiled",
                             mesh.vertices.size(), authored, kRoomW * kRoomH, standing_objects, mesh.unauthored_cells,
                             mesh.profiled_cells);
            }
        };
        report_summary();
        std::string unauthored;
        int listed = 0;
        for (int i = 0; i < kRoomW * kRoomH && listed < 24; ++i) {
            if (mesh.cells[i].authored) continue;
            // One entry per distinct metatile, not per cell: the author needs the list of lines to
            // write, and forty repeats of the same floor tile is not that list.
            const auto id = std::format("${:02x}", mesh.cells[i].metatile);
            if (unauthored.find(id) != std::string::npos) continue;
            unauthored += (unauthored.empty() ? "" : " ") + id;
            ++listed;
        }
        if (pattern_fallback) {
            lucent::debug("world", "  unmatched metatiles on map ${:02x}: {}", map, unauthored);
        } else {
            lucent::warn("world", "  unauthored metatiles on map ${:02x}: {}", map, unauthored);
        }
    }
    return mesh;
}

SpriteBatch build_actor_sprite_batch(std::span<const ActorSprite> actors, bool contact_shadows,
                                     const RoomMesh* terrain) {
    SpriteBatch batch;
    std::vector<SpriteVertex> shadows;

    for (const ActorSprite& actor : actors) {
        const float guest_x          = static_cast<float>(actor.foot_x) / 16.0f;
        const float guest_z          = static_cast<float>(actor.foot_y) / 16.0f;
        const TerrainPoint projected = terrain ? terrain->project_guest(guest_x, guest_z, actor.on_vine)
                                               : TerrainPoint{.x = guest_x, .y = 0.0f, .z = guest_z};
        const float wx = projected.x, wy = projected.y, wz = projected.z;
        ++batch.actors_resolved;

        if (actor.player) {
            batch.player_found = true;
            batch.player_x     = wx;
            batch.player_y     = wy;
            batch.player_z     = wz;
            if (actor.hide) continue;
        }

        if (contact_shadows) {
            constexpr float kShadowX = 0.32f, kShadowZ = kShadowX * 0.62f;
            const float y           = wy + 0.02f;
            const SpriteVertex q[4] = {{wx - kShadowX, y, wz - kShadowZ, 0.0f, 0.0f, 0.0f, 0.0f, -1.0f, 0.0f},
                                       {wx + kShadowX, y, wz - kShadowZ, 1.0f, 0.0f, 0.0f, 0.0f, -1.0f, 0.0f},
                                       {wx + kShadowX, y, wz + kShadowZ, 1.0f, 1.0f, 0.0f, 0.0f, -1.0f, 0.0f},
                                       {wx - kShadowX, y, wz + kShadowZ, 0.0f, 1.0f, 0.0f, 0.0f, -1.0f, 0.0f}};
            for (const int corner : {0, 1, 2, 0, 2, 3}) shadows.push_back(q[corner]);
        }

        const std::array<std::uint8_t, 2> tiles{actor.tile_left, actor.tile_right};
        const std::array<std::uint8_t, 2> attrs{actor.attr_left, actor.attr_right};
        for (int piece = 0; piece < 2; ++piece) {
            const bool flip_x   = (attrs[piece] & 0x20) != 0;
            const bool flip_y   = (attrs[piece] & 0x40) != 0;
            const int bank      = (attrs[piece] & 0x08) ? 256 : 0;
            const float palette = static_cast<float>(attrs[piece] & 0x07);
            const float x_lo = static_cast<float>(piece - 1) * 0.5f, x_hi = x_lo + 0.5f;
            for (int half = 0; half < 2; ++half) {
                const int slot = bank + (tiles[piece] & 0xFE) + (flip_y ? 1 - half : half);
                batch.referenced_tiles.set(static_cast<std::size_t>(slot));
                float u0 = (slot % 16) / 16.0f + kBgHalfTexelU, u1 = u0 + 1.0f / 16.0f - 2.0f * kBgHalfTexelU;
                float v0 = (slot / 16) / 32.0f + kBgHalfTexelV, v1 = v0 + 1.0f / 32.0f - 2.0f * kBgHalfTexelV;
                if (flip_x) std::swap(u0, u1);
                if (flip_y) std::swap(v0, v1);

                const float y_lo = static_cast<float>(1 - half) * 0.5f, y_hi = y_lo + 0.5f;
                const float guest_y_lo     = static_cast<float>(actor.foot_y + (half - 1) * 8);
                const float guest_y_hi     = static_cast<float>(actor.foot_y + (half - 2) * 8);
                const SpriteVertex quad[4] = {{wx, wy, wz, u0, v1, x_lo, y_lo, palette, guest_y_lo},
                                              {wx, wy, wz, u1, v1, x_hi, y_lo, palette, guest_y_lo},
                                              {wx, wy, wz, u1, v0, x_hi, y_hi, palette, guest_y_hi},
                                              {wx, wy, wz, u0, v0, x_lo, y_hi, palette, guest_y_hi}};
                for (const int corner : {0, 1, 2, 0, 2, 3}) batch.vertices.push_back(quad[corner]);
                ++batch.quads;
            }
        }
        lucent::debug("render",
                      "  native actor slot {}: foot ({},{}) tiles ${:02x}/${:02x} attrs ${:02x}/${:02x} "
                      "at ({:.2f}, {:.2f})",
                      actor.slot, actor.foot_x, actor.foot_y, actor.tile_left, actor.tile_right, actor.attr_left,
                      actor.attr_right, wx, wz);
    }

    batch.vertices.insert(batch.vertices.begin(), shadows.begin(), shadows.end());
    batch.shadow_vertices = static_cast<int>(shadows.size());
    lucent::debug("render", "native actors: {} character(s), {} sprite quad(s), zero OAM inputs", batch.actors_resolved,
                  batch.quads);
    return batch;
}

} // namespace ffa::world
