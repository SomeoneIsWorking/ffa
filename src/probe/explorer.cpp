#include "probe/explorer.h"

#include "lucent/log.h"
#include "probe/room_attr.h"
#include "world/collision.h"

#include <algorithm>
#include <array>
#include <cstdlib>

namespace ffa::probe {
namespace {

std::uint32_t room_key(const game::Room& r) {
    return static_cast<std::uint32_t>(r.map) << 16 | static_cast<std::uint32_t>(r.x) << 8 | r.y;
}

gb::Button button_for(int dir) {
    switch (dir) {
        case 0: return gb::Button::kRight;
        case 1: return gb::Button::kLeft;
        case 2: return gb::Button::kUp;
        default: return gb::Button::kDown;
    }
}

// Which way each heading pushes, in 8-pixel tile units.
constexpr int kDx[4] = {+1, -1, 0, 0};
constexpr int kDy[4] = {0, 0, -1, +1};

}  // namespace

bool Explorer::bind(const world::RomData* rom, std::string& error) {
    if (rom == nullptr || !rom->loaded()) {
        error = "explorer needs the ROM's metatile attributes; refusing to wander blind and call "
                "the result coverage";
        return false;
    }
    rom_ = rom;
    return true;
}

// CAN THE PLAYER STEP OUT OF (bd, be) HEADING `dir`? Asked the way the GAME asks it.
//
// This used to ask "is grid cell (d,e) walkable", which is a different question and quietly a
// wrong one. The game never evaluates a cell in isolation: getObjectPositionAndCollisionInfo
// ($0678) turns the object's pixel position into D = (y>>3)-2, E = (x>>3)-1; the movement call site
// then applies a DIRECTION-SPECIFIC adjustment (inc D south $0719, inc E east $074e, dec E west
// $0786, dec D north $07bd); and checkObjectTileCollisions ($18c0) adds one more inc D before
// reading the pair of metatiles. Only then does checkTileCollision see a D and an E.
//
// The difference did not show while kDoorDependent was answered by a hand-drawn guess about where
// doorways sit, because that guess ignored coordinates. The real door path does not: it increments
// E at $19d9 and tests bit 0 of it at $19f9, so being one off in E inverts the verdict on half the
// cells. Issue #38 is that regression, measured — substituting the verified rule into the old
// grid question dropped ffa.state from 2476 steps to 155. The rule was never the problem.
bool Explorer::far_side_open(const game::Snapshot& s, int d, int e, int dir) const {
    // Room coordinates of the neighbour, and the cell we would arrive on. A room is 10x8
    // metatiles; d and e are 8-pixel units, so the metatile is (d/2, e/2) and crossing an edge
    // lands on the OPPOSITE edge's row or column with the other axis preserved.
    const int mrow = d / 2, mcol = e / 2;
    int nx = s.room.x, ny = s.room.y, cell;
    switch (dir) {
        case 0: nx += 1; cell = mrow * 10 + 0; break;              // east  -> their column 0
        case 1: nx -= 1; cell = mrow * 10 + 9; break;              // west  -> their column 9
        case 2: ny -= 1; cell = 7 * 10 + mcol; break;              // north -> their row 7
        default: ny += 1; cell = 0 * 10 + mcol; break;             // south -> their row 0
    }
    if (nx < 0 || ny < 0 || mrow < 0 || mrow > 7 || mcol < 0 || mcol > 9) return false;

    const std::uint32_t key = static_cast<std::uint32_t>(s.room.map) << 16 |
                              static_cast<std::uint32_t>(nx) << 8 | static_cast<std::uint32_t>(ny);
    auto it = neighbour_cache_.find(key);
    if (it == neighbour_cache_.end()) {
        std::string err;
        // A room off the edge of the map decodes to nothing, and that is the right answer: there
        // is no terrain to continue into. The empty vector is cached so it is not re-attempted.
        it = neighbour_cache_.emplace(key, rom_->room_grid(s.room.map, nx, ny, err)).first;
    }
    if (it->second.size() != 80) return false;

    const auto mts = rom_->metatiles(s.room.map);
    const std::uint8_t mti = it->second[static_cast<std::size_t>(cell)];
    if (mti >= mts.size()) return false;
    // renders_as_floor() is (attr & $30) != 0 — walkable at least in part. A cell the far room
    // also calls door-dependent is a wall meeting a wall, which is not a way through.
    return mts[mti].renders_as_floor();
}

bool Explorer::can_step(const game::Snapshot& s, int bd, int be, int dir) const {
    const auto mts = rom_->metatiles(s.room.map);
    if (mts.empty()) return false;

    // $0719/$074e/$0786/$07bd, then $18c0's inc D. Byte arithmetic: these are registers, and a
    // west step out of column 0 wraps E to 255, which is what drives $16af's bit-7 clamp branch.
    const std::uint8_t d = static_cast<std::uint8_t>(bd + (dir == 3 ? 1 : dir == 2 ? -1 : 0) + 1);
    const std::uint8_t e = static_cast<std::uint8_t>(be + (dir == 0 ? 1 : dir == 1 ? -1 : 0));

    // $18c7-$18d4: the two HORIZONTALLY ADJACENT metatiles, ANDed.
    const std::uint16_t attr = static_cast<std::uint16_t>(
        room_attr(s.room, mts, d, e) & room_attr(s.room, mts, d, static_cast<std::uint8_t>(e + 1)));

    // NO DoorContext, ON PURPOSE, AND THE REASON IS MEASURED WHILE THE MECHANISM IS NOT.
    //
    // The door path is transcribed and verified 456/456 against the game's own calls (claim C028),
    // so using it here looks obviously right. It measurably is not: ffa.state drops 2476 steps ->
    // 155 and dx.state 2215 -> 1100. An A/B that holds this function's coordinate chain fixed and
    // swaps ONLY the door verdict restores both exactly, so the door verdict is the cause and the
    // coordinates are not.
    //
    // WHY the true rule plans worse than a guess is NOT established, and two confident explanations
    // have already been wrong (issue #38, claim C029 falsified). What is known: the rule is right
    // about calls the game MADE, and a planner asks about moves nobody made. A door is a thing the
    // game opens given state the planner does not have, so "correct" and "useful for planning" are
    // not the same property here — an optimistic guess that observation can correct beats an
    // accurate refusal that ends the search. Do not re-substitute the rule without an A/B.
    //
    // The probe, which reads the real registers out of the guest, uses the real rule.

    switch (world::tile_collision(s.player_entity().collision, attr, d, e)) {
        case world::Passability::kPassable:
            ++stats_.rule_passable;
            return true;
        case world::Passability::kBlocked:
            ++stats_.rule_blocked;
            if (world::land_class(attr) == world::LandClass::kHalfParity) {
                ++stats_.blocked_half_parity;
                // See set_exercise_parity: stepping in is how the game gets asked at all.
                if (exercise_parity_) { ++stats_.parity_entered; return true; }
            } else {
                ++stats_.blocked_solid;
            }
            return false;
        case world::Passability::kDoorDependent: {
            // Walls AND doorways land here. Be optimistic only where a doorway plausibly is -- the
            // middle of an edge -- and pessimistic elsewhere. Being optimistic about the whole
            // outer ring walked the player into the boundary wall (issue #37); corners are never
            // doorways. Observation corrects whatever this gets wrong.
            ++stats_.rule_declined;
            const bool lr = (e <= 1 || e >= 18), tb = (d <= 1 || d >= 14);
            if (!lr && !tb) return false;      // interior: door-dependent means wall
            if (lr && tb) return false;        // a corner is never a doorway
            // THE FAR SIDE, not the middle of the edge. The old test was `d >= 6 && d <= 9` for a
            // horizontal boundary — a doorway sits in the middle of a wall, which is an INTERIOR's
            // geometry. Room (7,4)'s west opening is at metatile rows 5-6 and was refused by it,
            // so the BFS could not walk to a cell plan() was willing to aim at. Widening the band
            // to the whole ring was measured and is WORSE (issue #41: 33 room changes -> 22),
            // because then the planner walks at walls. Asking whether the terrain CONTINUES is
            // neither guess: it reads the neighbouring room out of the ROM.
            return far_side_open(s, d, e, dir);
        }
    }
    return false;
}

// DOES THE REAL DOOR PATH EVER LET THE PLAYER OUT OF A ROOM?
//
// This is the measurement issue #38 named and did not have. Two explanations for why the verified
// rule plans worse than a guess have already been wrong, so instead of a third story: walk the
// room's boundary ring, ask BOTH rules whether an outward step is allowed, and count.
//
// IT ALREADY KILLED THE THIRD STORY. The guess was that the real path allows nothing out, leaving
// the planner unable to target an exit. It is the OPPOSITE: on ffa.state the real path allows 110
// outward steps across 4 rooms where the heuristic allows 83. The rule that plans worse is the
// MORE permissive one, so the failure is misplaced permission, not refusal. A real room has one or
// two exits, so both rules are wrong by a wide margin; the heuristic is wrong in a way that
// happens to concentrate its guesses where doors actually are.
//
// Run once per room ENTERED, on rooms the explorer actually reaches, so the denominator is real
// play rather than a sweep over rooms nobody visits.
// GROUND TRUTH, AND THE ONLY KIND THIS EXPLORER CAN GET. When the room changes, the cell the
// player was standing on and the heading it was holding were a genuine, walkable exit — the game
// just proved it. Both rules are scored against those, which is the discriminator run against a
// POSITIVE class rather than counted over the ring in the abstract.
//
// The negative class is the edge audit above: cells each rule permits. A rule that says yes to
// everything scores perfectly here and terribly there, so the two numbers only mean something
// together — permission count AND real-exit recall.
void Explorer::score_real_exit(const game::Snapshot& s) {
    const int bd = (last_y_ >> 3) - 2;
    const int be = (last_x_ >> 3) - 1;
    const int dir = static_cast<int>(heading_);
    if (bd < 0 || be < 0 || bd > 15 || be > 19) return;
    ++stats_.real_exits;

    const auto mts = rom_->metatiles(s.room.map);
    if (mts.empty()) return;
    const std::uint8_t d = static_cast<std::uint8_t>(bd + (dir == 3 ? 1 : dir == 2 ? -1 : 0) + 1);
    const std::uint8_t e = static_cast<std::uint8_t>(be + (dir == 0 ? 1 : dir == 1 ? -1 : 0));
    const std::uint16_t attr = static_cast<std::uint16_t>(
        room_attr(s.room, mts, d, e) & room_attr(s.room, mts, d, static_cast<std::uint8_t>(e + 1)));
    const auto mode = s.player_entity().collision;

    world::DoorContext door;
    door.encoding = s.room.encoding_type;
    door.dir_flags = static_cast<std::uint8_t>(dir == 0 ? 0x01 : dir == 1 ? 0x02
                                               : dir == 2 ? 0x04 : 0x00);
    door.metatile_attr = [&](int dd, int ee) {
        return room_attr(s.room, mts, static_cast<std::uint8_t>(dd), static_cast<std::uint8_t>(ee));
    };
    if (world::tile_collision(mode, attr, d, e, &door) != world::Passability::kBlocked)
        ++stats_.real_exits_real_rule;

    const auto plain = world::tile_collision(mode, attr, d, e);
    bool heur = plain != world::Passability::kBlocked;
    if (plain == world::Passability::kDoorDependent) {
        const bool lr = (e <= 1 || e >= 18), tb = (d <= 1 || d >= 14);
        heur = (lr && !tb && d >= 6 && d <= 9) || (tb && !lr && e >= 8 && e <= 11);
    }
    if (heur) ++stats_.real_exits_heuristic;

    lucent::debug("explore",
                  "real exit map ${:02x} room ({},{}) from cell ({},{}) heading {}: real rule {}, "
                  "heuristic {}",
                  s.room.map, s.room.x, s.room.y, bd, be, dir,
                  world::tile_collision(mode, attr, d, e, &door) != world::Passability::kBlocked
                      ? "ALLOWS" : "blocks",
                  heur ? "ALLOWS" : "blocks");
}

void Explorer::audit_edges(const game::Snapshot& s) {
    const auto mts = rom_->metatiles(s.room.map);
    if (mts.empty()) return;
    constexpr int W = 20, H = 16;
    ++stats_.rooms_audited;

    int real_open = 0, heur_open = 0, tried = 0;
    for (int bd = 0; bd < H; ++bd) {
        for (int be = 0; be < W; ++be) {
            // Which way is OUT of the room from this ring cell? Interior cells have no answer.
            int dir = -1;
            if (be <= 0) dir = 1;                 // west
            else if (be >= W - 1) dir = 0;        // east
            else if (bd <= 0) dir = 2;            // north
            else if (bd >= H - 1) dir = 3;        // south
            if (dir < 0) continue;
            ++tried;

            const std::uint8_t d =
                static_cast<std::uint8_t>(bd + (dir == 3 ? 1 : dir == 2 ? -1 : 0) + 1);
            const std::uint8_t e = static_cast<std::uint8_t>(be + (dir == 0 ? 1 : dir == 1 ? -1 : 0));
            const std::uint16_t attr = static_cast<std::uint16_t>(
                room_attr(s.room, mts, d, e) &
                room_attr(s.room, mts, d, static_cast<std::uint8_t>(e + 1)));

            world::DoorContext door;
            door.encoding = s.room.encoding_type;
            door.dir_flags = static_cast<std::uint8_t>(dir == 0 ? 0x01 : dir == 1 ? 0x02
                                                       : dir == 2 ? 0x04 : 0x00);
            door.metatile_attr = [&](int dd, int ee) {
                return room_attr(s.room, mts, static_cast<std::uint8_t>(dd),
                                 static_cast<std::uint8_t>(ee));
            };
            const auto mode = s.player_entity().collision;
            if (world::tile_collision(mode, attr, d, e, &door) != world::Passability::kBlocked) {
                ++real_open;
                stats_.sides[room_key(s.room)].rule_open |= static_cast<std::uint8_t>(1u << dir);
            }

            // The heuristic, evaluated on the same cell so the two are comparable.
            if (world::tile_collision(mode, attr, d, e) == world::Passability::kDoorDependent) {
                const bool lr = (e <= 1 || e >= 18), tb = (d <= 1 || d >= 14);
                if ((lr && !tb && d >= 6 && d <= 9) || (tb && !lr && e >= 8 && e <= 11)) ++heur_open;
            } else if (world::tile_collision(mode, attr, d, e) != world::Passability::kBlocked) {
                ++heur_open;
            }
        }
    }
    stats_.edge_cells += tried;
    stats_.edge_real_open += real_open;
    stats_.edge_heur_open += heur_open;
    lucent::debug("explore",
                  "edge audit map ${:02x} room ({},{}): {} ring cell(s) — real door path allows "
                  "{} outward step(s), the doorway heuristic allows {}",
                  s.room.map, s.room.x, s.room.y, tried, real_open, heur_open);
}

bool Explorer::learned_blocked(std::uint32_t rk, int d, int e, int dir) const {
    return blocked_.count((static_cast<std::uint64_t>(rk) << 24) |
                          (static_cast<std::uint64_t>(d & 31) << 12) |
                          (static_cast<std::uint64_t>(e & 31) << 4) |
                          static_cast<std::uint64_t>(dir)) != 0;
}

Explorer::Dir Explorer::plan(const game::Snapshot& s) {
    const auto& p = s.player_entity();
    // BASE coordinates, straight out of getObjectPositionAndCollisionInfo ($0678) with NO
    // adjustment. The grid used to carry $18c0's inc D baked in, which made every cell index a
    // coordinate that only made sense for one of the four directions. can_step() applies the
    // call-site adjustment and the inc D itself, per direction, because that is what the game does.
    const int sd = (p.y >> 3) - 2;
    const int se = (p.x >> 3) - 1;
    const std::uint32_t rk = room_key(s.room);
    // CLAMP, DO NOT BAIL. At x=0 the chain gives e = (0>>3)-1 = -1, and the old guard returned
    // kNone there — so the planner never ran, no button was pressed, and the player sat still
    // forever. That single `return` is issue #37: not the game, not a menu, not collision. The
    // game itself clamps these coordinates (getRoomMetaTileAttributes, bank00:$16af); so does this.
    const int start_d = sd < 0 ? 0 : sd > 15 ? 15 : sd;
    const int start_e = se < 0 ? 0 : se > 19 ? 19 : se;

    constexpr int W = 20, H = 16;
    std::array<int, W * H> first_step{};
    std::array<bool, W * H> seen{};
    first_step.fill(-1);
    seen.fill(false);

    // The cell the player is STANDING ON is walkable, whatever the rule thinks: the game put it
    // there. BFS used to start from a cell its own heuristic rejected — which happens every time
    // the player steps through a doorway into x=0 — find nothing reachable, and fall back to
    // random flailing that then learned every direction was blocked. The start is never re-tested.
    std::array<int, W * H> queue{};
    int head = 0, tail = 0;
    queue[tail++] = start_d * W + start_e;
    seen[start_d * W + start_e] = true;

    int best_cell = -1, best_score = -1;
    while (head < tail) {
        const int cur = queue[head++];
        const int cd = cur / W, ce = cur % W;

        // Is this a place worth walking to? Leaving the room is the point; leaving toward a room
        // nobody has seen is the point of the point.
        int score = 0;
        const bool edge = cd <= 0 || cd >= H - 1 || ce <= 0 || ce >= W - 1;
        // Standing ON the boundary ring is how the player got trapped, so a cell there is only a
        // goal if it is plausibly a doorway; otherwise it is somewhere to avoid, not aim for.
        if (edge) {
            // A DOORWAY IN THE MIDDLE OF EACH WALL IS AN INTERIOR'S GEOMETRY, NOT THE OVERWORLD'S.
            // This band — the middle two metatiles of a side — is right for maps $03 and $0d,
            // where a room is walled and has one opening per side. The overworld is continuous
            // terrain: you leave room (7,4) for (8,4) by walking off the right edge ANYWHERE the
            // ground continues. Applied there it means a side whose middle happens to be cliff or
            // water can never be aimed at, which is how the explorer stayed in a 4-room pocket for
            // 120000 frames while its own edge audit said the rule allowed 131 outward steps.
            //
            // So the band is now the FALLBACK, and the first question is the one with an answer in
            // the ROM: does the collision rule let this cell step outward? Where it does, that is a
            // way out whatever the room's shape. Where nothing on the ring does — a walled interior
            // whose door the heuristic cannot see — the band still supplies a guess.
            const int out_dir = ce >= W - 1 ? 0 : ce <= 0 ? 1 : cd <= 0 ? 2 : 3;
            const bool rule_lets_out = can_step(s, cd, ce, out_dir);
            const bool door_col = ce >= 8 && ce <= 11;
            const bool door_row = cd >= 6 && cd <= 9;
            const bool in_band = ((ce <= 0 || ce >= W - 1) && door_row) ||
                                 ((cd <= 0 || cd >= H - 1) && door_col);
            if (!rule_lets_out && !in_band) goto skip_goal;
        }
        if (edge) {
            score = 2;
            const int nx = s.room.x + (ce >= W - 1 ? 1 : ce <= 0 ? -1 : 0);
            const int ny = s.room.y + (cd >= H - 1 ? 1 : cd <= 0 ? -1 : 0);
            if (nx >= 0 && ny >= 0) {
                const std::uint32_t nk = static_cast<std::uint32_t>(s.room.map) << 16 |
                                         static_cast<std::uint32_t>(nx) << 8 |
                                         static_cast<std::uint32_t>(ny);
                if (!visited_rooms_.count(nk)) score = 4;
                // The doorway we just came out of is a legal route but the least interesting one.
                if (came_from_ != Dir::kNone) {
                    const int back = static_cast<int>(came_from_);
                    const bool is_back = (back == 0 && ce >= W - 1) || (back == 1 && ce <= 0) ||
                                         (back == 2 && cd <= 0) || (back == 3 && cd >= H - 1);
                    if (is_back) score = 1;
                }
            }
        }
        // TIES GO TO THE NEAREST, and that is deliberate — BFS order is distance order, so `>`
        // keeps the first-reached cell of an equal score. A seeded tie-break was tried here to make
        // --wander-seed vary the route and it COLLAPSED coverage from 4 rooms to 1: the goal is
        // re-planned every 96 frames, so randomising it makes the explorer oscillate between two
        // doorways and commit to neither. Diversifying the route would have to be a choice made
        // once per room ENTRY and held, which is a different design; see issue #41.
        if (score > best_score) { best_score = score; best_cell = cur; }
    skip_goal:

        for (int dir = 0; dir < 4; ++dir) {
            const int nd = cd + kDy[dir], ne = ce + kDx[dir];
            if (nd < 0 || ne < 0 || nd >= H || ne >= W) continue;
            const int nxt = nd * W + ne;
            if (seen[nxt]) continue;
            if (learned_blocked(rk, cd, ce, dir)) continue;
            // Always allow stepping INWARD off the boundary ring. The player arrives at x=0 by
            // walking through a doorway, and the door heuristic calls the whole ring unwalkable,
            // so without this every neighbour of the arrival cell is rejected and the explorer is
            // stranded the moment it succeeds at leaving a room.
            const bool on_ring = cd <= 0 || cd >= H - 1 || ce <= 0 || ce >= W - 1;
            const bool inward = on_ring && !(nd <= 0 || nd >= H - 1 || ne <= 0 || ne >= W - 1);
            if (!inward && !can_step(s, cd, ce, dir)) continue;
            seen[nxt] = true;
            first_step[nxt] = (cur == start_d * W + start_e) ? dir : first_step[cur];
            queue[tail++] = nxt;
        }
    }

    // WHY A SIDE IS NEVER AIMED AT. The per-side audit says the rule opens sides the planner never
    // uses; this says which of the three possible reasons applies, per replan, on the `explore`
    // debug channel. Reachability is the question a score cannot answer: a doorway the BFS never
    // arrives at is not a rejected goal, it is a goal that was never a candidate.
    if (lucent::channel_on("explore")) {
        int reach[4] = {0, 0, 0, 0}, cand[4] = {0, 0, 0, 0};
        int flooded = 0, step_ok = 0, step_tried = 0, by_dir[4] = {0, 0, 0, 0};
        int par[4] = {0, 0, 0, 0}, par_all[4] = {0, 0, 0, 0};
        for (int i = 0; i < W * H; ++i) {
            const int q = ((i / W) & 1) * 2 + ((i % W) & 1);
            ++par_all[q];
            if (seen[i]) { ++flooded; ++par[q]; }
        }
        for (int cd = 0; cd < H; ++cd) {
            for (int ce = 0; ce < W; ++ce) {
                for (int dir = 0; dir < 4; ++dir) {
                    ++step_tried;
                    if (can_step(s, cd, ce, dir)) { ++step_ok; ++by_dir[dir]; }
                }
            }
        }
        for (int cd = 0; cd < H; ++cd) {
            for (int ce = 0; ce < W; ++ce) {
                int dir = -1;
                if (ce <= 0) dir = 1;
                else if (ce >= W - 1) dir = 0;
                else if (cd <= 0) dir = 2;
                else if (cd >= H - 1) dir = 3;
                if (dir < 0) continue;
                if (seen[cd * W + ce]) ++reach[dir];
                // The SAME test plan() now applies, not the band it used to. A diagnostic that
                // reports what the planner would have accepted last week is worse than none.
                if (can_step(s, cd, ce, dir)) ++cand[dir];
            }
        }
        lucent::debug("explore",
                      "plan map ${:02x} room ({},{}) from ({},{}): goal cell {} score {} -> dir {}"
                      "   BFS flooded {}/{} cell(s) [by (d&1,e&1): {}/{} {}/{} {}/{} {}/{}], "
                      "can_step allows {}/{} moves (E{} W{} N{} S{})"
                      "   ring REACHED by BFS E{} W{} N{} S{}   can_step lets OUT E{} W{} N{} S{}",
                      s.room.map, s.room.x, s.room.y, start_e, start_d, best_cell, best_score,
                      best_cell >= 0 ? first_step[best_cell] : -1, flooded, W * H,
                      par[0], par_all[0], par[1], par_all[1], par[2], par_all[2], par[3],
                      par_all[3], step_ok,
                      step_tried, by_dir[0], by_dir[1], by_dir[2], by_dir[3],
                      reach[0], reach[1], reach[2],
                      reach[3], cand[0], cand[1], cand[2], cand[3]);
    }

    if (best_cell < 0 || first_step[best_cell] < 0) {
        // Nothing reachable is worth going to — including the cell we are standing on. Try any
        // direction observation has not ruled out, so the explorer keeps generating evidence
        // instead of freezing on a spot the rule has no opinion about.
        for (int i = 0; i < 4; ++i) {
            const int dir = static_cast<int>((rng_ >> 8) + i) & 3;
            if (!learned_blocked(rk, start_d, start_e, dir)) return static_cast<Dir>(dir);
        }
        for (int dir = 0; dir < 4; ++dir)
            blocked_.erase((static_cast<std::uint64_t>(rk) << 24) |
                           (static_cast<std::uint64_t>(start_d & 31) << 12) |
                           (static_cast<std::uint64_t>(start_e & 31) << 4) | dir);
        return static_cast<Dir>((rng_ >> 8) & 3);
    }
    return static_cast<Dir>(first_step[best_cell]);
}

void Explorer::unstick(gb::Machine& machine, const game::Snapshot& s, int age, bool in_world) {
    // A HELD BUTTON IS ONE PRESS. The game edges its input, so the button has to be let go before
    // it counts again: press for four frames, release for four, and rotate which button on each
    // eight-frame cycle.
    if ((age % 8) >= 4) return;
    if (age % 8 == 0) {
        ++stats_.unstick_presses;
        if (s.main_state != 0x00) ++stats_.unstick_in_menu;
    }

    // WHETHER START HELPS DEPENDS ENTIRELY ON WHETHER THE PLAYER IS IN THE WORLD, and that is the
    // whole reason it took two attempts to get right. With no player object on screen the game is
    // on a title, save-select or intro screen and START is often the ONLY button that advances it:
    // dx.state opens on exactly such a screen, and a rotation without START leaves it there for all
    // 20,000 frames, 0 steps taken. Once the player IS in the world the sign flips — START opens
    // windowMenuStartSpecial (bank02:$4852), and bank00:$1d20 gates every player-side per-frame
    // update behind wMainGameState being $00, so the menu freezes the player outright. Watching
    // wMainGameState through a run showed the explorer opening that menu itself and then walking
    // the $00 -> $11 -> $0f -> $10 chain for the rest of the run: the action meant to end a stall
    // was causing one.
    const int cycle = (age / 8) % (in_world ? 2 : 3);
    machine.set_button(cycle == 0   ? gb::Button::kA
                       : cycle == 1 ? gb::Button::kB
                                    : gb::Button::kStart,
                       true);
}

void Explorer::step(gb::Machine& machine, const game::Snapshot& s) {
    ++stats_.frames;
    rng_ = rng_ * 1664525u + 1013904223u;

    const auto& p = s.player_entity();
    for (int i = 0; i < 4; ++i) machine.set_button(button_for(i), false);
    machine.set_button(gb::Button::kA, false);
    machine.set_button(gb::Button::kB, false);
    // START TOO. The unstick presses it and nothing ever released it, so the FIRST time the
    // rotation reached START the button stayed down for the rest of the process — and the game
    // edges its input, so a held START is not a repeated press but a permanently asserted one.
    // Measured: a run held START from about frame 1700 and then sat in wMainGameState $10 for the
    // remaining 18000 frames, taking 0 further steps, while the same dialog reloaded from a save
    // state cleared in 261 frames with a fresh (all-released) pad.
    machine.set_button(gb::Button::kStart, false);

    // NOT onscreen(): that requires x < 160, and 160 is exactly where the player STANDS while
    // stepping through the right-hand doorway. Using it here made the explorer walk to the edge,
    // decide the player had left the world, and let go of the d-pad — parking it there for 19,755
    // frames. The question that actually matters is whether the slot is IN USE, i.e. not the
    // (248,0) park position, and that is what this asks.
    const bool in_world = p.active() && !(p.x == 248 && p.y == 0);

    // THE GAME'S OWN GATE, NOT A PROXY FOR IT. bank00:$1d20 runs no player-side per-frame update
    // unless wMainGameState is $00, so while it is anything else the d-pad does nothing at all.
    //
    // The explorer used to infer this from the player OBJECT instead — "is the slot in use" — and
    // that is wrong for the commonest case there is. An overworld dialog leaves the player standing
    // in the room, so the slot says yes, the planner keeps steering into a text box, and the stats
    // reported "0 frame(s) player parked" through 6000 frames of exactly that. What the state
    // actually was: $10, a SCRIPT holding the game (claim C033) parked on wScriptCommand $04, the
    // sTXT opcode — a dialog, waiting for a button and never getting a considered one. Two rooms in
    // 30000 frames, and the flag hunting for the town read it as a route problem (issue #41).
    if (s.main_state != 0x00) {
        ++stats_.skip_frozen;
        ++stats_.frozen_by_state[s.main_state];
        // heading_ is KEPT. It is a plan, not an input, and a room transition runs with
        // wMainGameState non-zero — so clearing it here threw away the one thing that says which
        // way the room was left. That is why "REAL EXITS the game itself performed" was 0 on every
        // run: the scoring, the came_from_ memory and the per-side audit are all gated on knowing
        // the heading at the moment the room register changes, and it was always None by then.
        // still_ must NOT climb here. It measures "the player will not move", and a frozen game is
        // not evidence about the terrain — letting it climb is how a dialog teaches the explorer
        // that the tile it is standing on is a dead end.
        still_ = 0;
        since_move_ = 0;
        ++frozen_frames_;
        // Press from the first frame, not after a delay: the delay exists for a player that MIGHT
        // still be walking, and this one provably is not. `in_world` picks the rotation — with the
        // player on screen START opens the menu and makes it worse.
        unstick(machine, s, frozen_frames_, in_world);
        return;
    }
    frozen_frames_ = 0;

    if (!in_world || s.room.scroll_direction != 0) {
        if (!in_world) ++stats_.skip_offscreen; else ++stats_.skip_scroll;
        heading_ = Dir::kNone;
        // THE PLAYER BEING PARKED IS USUALLY A DIALOG, NOT A DEAD END, and a d-pad-only explorer
        // sits in one forever — which is exactly what happened: 19,755 of 20,000 frames stuck
        // behind a text box. A human presses A. So does this, on a slow pulse (a held button is
        // one press; it has to be released between them) with an occasional START for the screens
        // that only that will clear.
        if (!in_world) {
            ++off_frames_;
            if (off_frames_ > 30) unstick(machine, s, off_frames_, false);
        }
        return;
    }
    off_frames_ = 0;

    const std::uint32_t rk = room_key(s.room);
    if (visited_rooms_.insert(rk).second) stats_.rooms_seen = static_cast<int>(visited_rooms_.size());
    if (rk != last_room_) {
        ++stats_.room_changes;
        if (stats_.route.empty() && last_room_ != 0xFFFFFFFF) stats_.route.push_back(last_room_);
        stats_.route.push_back(rk);
        // The cell and heading the player was on when the room changed IS a real exit. Score both
        // rules against it before the coordinates are overwritten.
        if (last_room_ != 0xFFFFFFFF && heading_ != Dir::kNone) score_real_exit(prev_snapshot_);
        // The side we LEFT the previous room through. Recorded against that room, not this one.
        if (last_room_ != 0xFFFFFFFF && heading_ != Dir::kNone) {
            stats_.sides[last_room_].used |=
                static_cast<std::uint8_t>(1u << static_cast<int>(heading_));
        }
        audit_edges(s);
        last_room_ = rk;
        // Remember which way we would have to go to undo the transition we just made.
        if (heading_ != Dir::kNone) {
            const int h = static_cast<int>(heading_);
            came_from_ = static_cast<Dir>(h == 0 ? 1 : h == 1 ? 0 : h == 2 ? 3 : 2);
        }
        if (heading_ != Dir::kNone) ++stats_.plan_ended_room;
        heading_ = Dir::kNone;      // a new room deserves a fresh decision
        since_move_ = 0;
    }

    const bool moved = (p.x != last_x_ || p.y != last_y_);
    if (moved) { ++stats_.steps_taken; since_move_ = 0; still_ = 0; }
    else { ++since_move_; ++still_; }

    // Observation overrides the rule. If a heading produced nothing for long enough that it cannot
    // be animation lag, that (spot, direction) is remembered as blocked and something else is
    // tried. This is what makes the explorer robust to the door path being unread.
    constexpr int kStuckFrames = 24;
    if (heading_ != Dir::kNone && since_move_ > kStuckFrames) {
        const int base_d = (last_y_ >> 3) - 2;
        const int base_e = (last_x_ >> 3) - 1;
        const std::uint64_t key = (static_cast<std::uint64_t>(rk) << 24) |
                                  (static_cast<std::uint64_t>(base_d & 31) << 12) |
                                  (static_cast<std::uint64_t>(base_e & 31) << 4) |
                                  static_cast<std::uint64_t>(heading_);
        if (blocked_.insert(key).second) ++stats_.learned_blocks;
        ++stats_.stuck_events;
        ++stats_.plan_ended_stuck;
        heading_ = Dir::kNone;
        since_move_ = 0;
    }

    // A PLAYER THAT IS IN THE WORLD AND STILL WILL NOT MOVE IS ALSO USUALLY A DIALOG. The first
    // version only pressed A when the slot was parked, so a text box that leaves the player on
    // screen froze the explorer at one tile with all four directions cycling uselessly — exactly
    // what happened at map $0e (1,0), (56,88). Long stillness gets the same treatment regardless
    // of where the player is.
    // `still_` and not `since_move_`: the stuck detector resets since_move_ every 24 frames,
    // so it could never reach this threshold and the unstick never fired.
    if (still_ > 90) unstick(machine, s, still_, /*in_world=*/true);

    prev_snapshot_ = s;
    last_x_ = p.x;
    last_y_ = p.y;

    // Re-plan when there is no heading, or periodically so a long corridor does not become a rut.
    constexpr int kMaxHold = 96;
    if (heading_ == Dir::kNone || held_ > kMaxHold) {
        if (heading_ != Dir::kNone) ++stats_.plan_ended_maxhold;
        heading_ = plan(s);
        held_ = 0;
        ++stats_.replans;
        if (heading_ == Dir::kNone) ++stats_.plan_none;
        else ++stats_.plan_dir[static_cast<int>(heading_)];
    }
    ++held_;

    if (heading_ != Dir::kNone) {
        ++stats_.plan_frames_held;
        ++stats_.pressed_dir[static_cast<int>(heading_)];
        machine.set_button(button_for(static_cast<int>(heading_)), true);
    }
}

void Explorer::report() const {
    const auto& t = stats_;
    lucent::info("explore",
                 "{} frame(s): {} distinct room(s), {} room change(s), {} step(s) taken, "
                 "{} replan(s)",
                 t.frames, t.rooms_seen, t.room_changes, t.steps_taken, t.replans);
    lucent::info("explore",
                 "  not driving: {} frame(s) the game was FROZEN (wMainGameState != $00 — a "
                 "dialog, script or menu holds it), {} frame(s) no player object, {} mid-scroll; "
                 "{} unstick press(es) to get out, {} of them while frozen",
                 t.skip_frozen, t.skip_offscreen, t.skip_scroll, t.unstick_presses,
                 t.unstick_in_menu);
    if (t.skip_frozen > 0) {
        lucent::Line line;
        line.add("  frozen by wMainGameState:");
        for (int v = 0; v < 256; ++v) {
            if (t.frozen_by_state[v] > 0) line.add(" ${:02x}x{}f", v, t.frozen_by_state[v]);
        }
        line.add("  ($10 is a script holding the game — claim C033)");
        line.flush(lucent::Level::Info, "explore");
    }
    if (t.frames > 0 && t.skip_frozen * 2 > t.frames) {
        lucent::warn("explore",
                     "  the game was frozen for {} of {} frame(s) — MOST of this run was spent "
                     "not being allowed to move, so its room coverage says more about what held "
                     "the game than about the map",
                     t.skip_frozen, t.frames);
    }
    if (!t.sides.empty()) {
        static constexpr const char* kDir[4] = {"E", "W", "N", "S"};
        lucent::info("explore",
                     "WHERE IT DID NOT GO, per room — sides the rule permits an outward step on, "
                     "and sides a transition was actually seen through. A side the rule opens that "
                     "was never used is a lead; a side the rule seals on every cell is either real "
                     "terrain or the heuristic being wrong, and issue #41 is about telling those "
                     "apart. A row with all four sides open and no transitions is probably not a "
                     "room at all: bank00:$2b59 ZEROES wRoomX and wRoomY during a map load and "
                     "$273f/$2743 write the new ones after, so a sample landing between them reads "
                     "(0,0). Measured with --watch wRoomX --watch wRoomY; left visible rather than "
                     "filtered, because a filter would also hide a genuine visit to (0,0).");
        for (const auto& [key, v] : t.sides) {
            lucent::Line line;
            line.add("    map ${:02x} room ({:2},{:2})  rule opens", (key >> 16) & 0xFF,
                     (key >> 8) & 0xFF, key & 0xFF);
            for (int d = 0; d < 4; ++d) line.add(" {}", (v.rule_open >> d) & 1 ? kDir[d] : "-");
            line.add("   used");
            for (int d = 0; d < 4; ++d) line.add(" {}", (v.used >> d) & 1 ? kDir[d] : "-");
            const std::uint8_t untried = static_cast<std::uint8_t>(v.rule_open & ~v.used);
            if (untried) {
                line.add("   OPEN BUT NEVER TAKEN:");
                for (int d = 0; d < 4; ++d) if ((untried >> d) & 1) line.add(" {}", kDir[d]);
            }
            line.flush(lucent::Level::Info, "explore");
        }
    }
    if (t.rule_blocked > 0) {
        lucent::info("explore",
                     "  of {} REFUSED move(s): {} by the half-tile parity branch, {} by a solid "
                     "cell. Parity is right about moves the game MADE, and a planner asks about "
                     "positions the movement code may never produce — if this is dominated by "
                     "parity, the 8-pixel grid is the wrong node set rather than the rule being "
                     "wrong.",
                     t.rule_blocked, t.blocked_half_parity, t.blocked_solid);
    }
    // THE ROUTE, AS A SHAPE. A tour and an oscillation report the same room count and the same
    // change count; only the order tells them apart, and the order is what was missing. Two kinds
    // of transition get named because both were invisible and both mattered: a PING-PONG (A->B->A,
    // the planner walking back the way it came) and a JUMP (a room change to a room that does not
    // share an edge with the previous one — the game moved the player, not the explorer).
    if (t.route.size() >= 2) {
        std::map<std::uint64_t, int> pingpong;
        int jumps = 0, adjacent = 0;
        for (std::size_t i = 1; i < t.route.size(); ++i) {
            const std::uint32_t a = t.route[i - 1], b = t.route[i];
            const int ax = (a >> 8) & 0xff, ay = a & 0xff, bx = (b >> 8) & 0xff, by = b & 0xff;
            const bool same_map = (a >> 16) == (b >> 16);
            if (same_map && std::abs(ax - bx) + std::abs(ay - by) == 1) ++adjacent; else ++jumps;
            if (i >= 2 && t.route[i - 2] == b)
                ++pingpong[std::min(a, b) * 0x1000000ull + std::max(a, b)];
        }
        int worst = 0;
        std::uint64_t worst_pair = 0;
        for (const auto& [pair, n] : pingpong)
            if (n > worst) { worst = n; worst_pair = pair; }
        lucent::Line r;
        r.add("  THE ROUTE, AS A SHAPE: {} transition(s) over {} distinct room(s) — {} between "
              "ADJACENT rooms (the explorer walked), {} JUMPS to a non-adjacent room (the game "
              "moved the player: a warp, a shutter transition or a death).",
              t.route.size() - 1, t.rooms_seen, adjacent, jumps);
        if (worst > 0) {
            const std::uint32_t a = static_cast<std::uint32_t>(worst_pair >> 24);
            const std::uint32_t b = static_cast<std::uint32_t>(worst_pair & 0xffffff);
            r.add(" The most-repeated PING-PONG is ${:02x} ({},{}) <-> ({},{}), {} time(s) — {}% of "
                  "all transitions. A high share here means the room count is measuring an "
                  "oscillation, not a tour.",
                  a >> 16, (a >> 8) & 0xff, a & 0xff, (b >> 8) & 0xff, b & 0xff, worst,
                  worst * 100 / static_cast<int>(t.route.size() - 1));
        } else {
            r.add(" No A->B->A ping-pong at all: every transition led somewhere the route had not "
                  "just come from.");
        }
        r.flush(lucent::Level::Info, "explore");
    } else {
        lucent::info("explore",
                     "  THE ROUTE, AS A SHAPE: {} transition(s) — too few to have a shape.",
                     t.route.empty() ? 0 : t.route.size() - 1);
    }
    {
        static constexpr const char* kDir[4] = {"E", "W", "N", "S"};
        lucent::Line line;
        line.add("  WHAT BECAME OF EACH PLAN: {} issued", t.replans);
        line.add(" — {} ended in a ROOM CHANGE, {} dropped by the stuck detector without the "
                 "player moving, {} replaced after 96 frames in the same room, {} had nothing to "
                 "suggest.", t.plan_ended_room, t.plan_ended_stuck, t.plan_ended_maxhold,
                 t.plan_none);
        line.flush(lucent::Level::Info, "explore");
        lucent::Line dirs;
        dirs.add("    planned");
        for (int d = 0; d < 4; ++d) dirs.add(" {}={}", kDir[d], t.plan_dir[d]);
        dirs.add("   pressed (frames)");
        for (int d = 0; d < 4; ++d) dirs.add(" {}={}", kDir[d], t.pressed_dir[d]);
        dirs.add("   a heading was live for {} of {} frame(s)", t.plan_frames_held, t.frames);
        dirs.flush(lucent::Level::Info, "explore");
        if (t.replans > 0 && t.plan_ended_stuck * 2 > t.replans) {
            lucent::warn("explore",
                         "  MOST plans die in the stuck detector: {} of {}. The planner's answer "
                         "is being discarded before it can move the player, which is why changing "
                         "what it answers does nothing.",
                         t.plan_ended_stuck, t.replans);
        }
    }
    const long asked = t.rule_passable + t.rule_blocked + t.rule_declined;
    lucent::info("explore",
                 "  REAL EXITS the game itself performed: {}. The door path allows {} of them, the "
                 "doorway heuristic {}. Read this WITH the edge audit — a rule that permits "
                 "everything scores 100% here and is useless.",
                 t.real_exits, t.real_exits_real_rule, t.real_exits_heuristic);
    if (t.real_exits < 5) {
        // The sample is the explorer's own room changes, so a run that explores badly cannot
        // produce the evidence needed to explain why it explores badly. Say so: "1 of 1" is not a
        // score, and this is the shape of number that gets quoted as one.
        lucent::warn("explore",
                     "  {} real exit(s) is TOO FEW TO DISCRIMINATE — both rules score the same on a "
                     "sample this size, and they would whether or not they differ. This measurement "
                     "needs a run that changes rooms often, which is the very thing that is broken.",
                     t.real_exits);
    }
    if (t.rooms_audited > 0) {
        lucent::info("explore",
                     "  EDGE AUDIT over {} room(s) entered, {} boundary cell(s): the real door "
                     "path allows {} outward step(s), the doorway heuristic allows {}. Neither "
                     "number is a count of REAL exits — a room has one or two — so the gap says "
                     "how differently the two rules are wrong, not which is right.",
                     t.rooms_audited, t.edge_cells, t.edge_real_open, t.edge_heur_open);
    }
    lucent::info("explore",
                 "  the rule was asked about {} (cell, direction) pair(s): {} passable, {} blocked, "
                 "{} left to the doorway heuristic (the door path needs the guest's C register, "
                 "which a hypothetical move cannot supply). A planner that finds nothing may be "
                 "looking at a room the rule calls solid.",
                 asked, t.rule_passable, t.rule_blocked, t.rule_declined);
    lucent::info("explore",
                 "  observation corrected the rule {} time(s) at {} distinct (spot, direction) "
                 "pair(s) — the door path is unread, so this is expected, not a fault",
                 t.stuck_events, t.learned_blocks);
    if (t.rooms_seen <= 1) {
        lucent::warn("explore",
                     "  only {} room(s) — the explorer did not get anywhere, so a harvest from this "
                     "run is not coverage. Check that the save state starts in the world.",
                     t.rooms_seen);
    }
}

}  // namespace ffa::probe
