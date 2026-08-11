#include "probe/explorer.h"

#include "lucent/log.h"
#include "world/collision.h"

#include <array>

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

// The collision rule as a PRIOR. Coordinates follow the same chain the game uses
// (world/collision.h): 8-pixel tiles, two horizontally adjacent metatiles ANDed.
bool Explorer::walkable(const game::Snapshot& s, int d, int e) const {
    if (d < 0 || e < 0 || d > 15 || e > 19) return false;
    const auto mts = rom_->metatiles(s.room.map);
    if (mts.empty()) return false;
    const auto attr_at = [&](int dd, int ee) -> std::uint16_t {
        const int col = (ee < 0 ? 0 : ee > 19 ? 19 : ee) >> 1;
        const int row = (dd < 0 ? 0 : dd > 15 ? 15 : dd) >> 1;
        const std::uint8_t idx = s.room.tile_at(col, row);
        return idx < mts.size() ? mts[idx].word() : 0;
    };
    const std::uint16_t attr =
        static_cast<std::uint16_t>(attr_at(d, e) & attr_at(d, e + 1));
    switch (world::tile_collision(s.player_entity().collision, attr,
                                  static_cast<std::uint8_t>(d), static_cast<std::uint8_t>(e))) {
        case world::Passability::kPassable:
            return true;
        case world::Passability::kBlocked:
            return false;
        case world::Passability::kDoorDependent: {
            // getDoorStatus is unread, so this class covers walls AND doorways — 55.7% of cells in
            // real rooms. Being optimistic about the whole outer ring (the first version) walked
            // the player into the boundary WALL at x=0, where E clamps to column 0 and every
            // direction then tests wall: issue #37. So be optimistic only where a doorway actually
            // is, which is the MIDDLE of an edge, and pessimistic everywhere else.
            const bool left_or_right = (e <= 1 || e >= 18);
            const bool top_or_bottom = (d <= 1 || d >= 14);
            if (left_or_right && !top_or_bottom) return d >= 6 && d <= 9;
            if (top_or_bottom && !left_or_right) return e >= 8 && e <= 11;
            return false;   // corners are never doorways
        }
    }
    return false;
}

bool Explorer::learned_blocked(std::uint32_t rk, int d, int e, int dir) const {
    return blocked_.count((static_cast<std::uint64_t>(rk) << 24) |
                          (static_cast<std::uint64_t>(d & 31) << 12) |
                          (static_cast<std::uint64_t>(e & 31) << 4) |
                          static_cast<std::uint64_t>(dir)) != 0;
}

Explorer::Dir Explorer::plan(const game::Snapshot& s) {
    const auto& p = s.player_entity();
    const int sd = (p.y >> 3) - 2 + 1;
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
            const bool door_col = ce >= 8 && ce <= 11;
            const bool door_row = cd >= 6 && cd <= 9;
            const bool plausible = ((ce <= 0 || ce >= W - 1) && door_row) ||
                                   ((cd <= 0 || cd >= H - 1) && door_col);
            if (!plausible) { if (score > best_score) {} goto skip_goal; }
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
            if (!inward && !walkable(s, nd, ne)) continue;
            seen[nxt] = true;
            first_step[nxt] = (cur == start_d * W + start_e) ? dir : first_step[cur];
            queue[tail++] = nxt;
        }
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

    // NOT onscreen(): that requires x < 160, and 160 is exactly where the player STANDS while
    // stepping through the right-hand doorway. Using it here made the explorer walk to the edge,
    // decide the player had left the world, and let go of the d-pad — parking it there for 19,755
    // frames. The question that actually matters is whether the slot is IN USE, i.e. not the
    // (248,0) park position, and that is what this asks.
    const bool in_world = p.active() && !(p.x == 248 && p.y == 0);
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
        last_room_ = rk;
        // Remember which way we would have to go to undo the transition we just made.
        if (heading_ != Dir::kNone) {
            const int h = static_cast<int>(heading_);
            came_from_ = static_cast<Dir>(h == 0 ? 1 : h == 1 ? 0 : h == 2 ? 3 : 2);
        }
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
        const int base_d = (last_y_ >> 3) - 2 + 1;
        const int base_e = (last_x_ >> 3) - 1;
        const std::uint64_t key = (static_cast<std::uint64_t>(rk) << 24) |
                                  (static_cast<std::uint64_t>(base_d & 31) << 12) |
                                  (static_cast<std::uint64_t>(base_e & 31) << 4) |
                                  static_cast<std::uint64_t>(heading_);
        if (blocked_.insert(key).second) ++stats_.learned_blocks;
        ++stats_.stuck_events;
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

    last_x_ = p.x;
    last_y_ = p.y;

    // Re-plan when there is no heading, or periodically so a long corridor does not become a rut.
    constexpr int kMaxHold = 96;
    if (heading_ == Dir::kNone || held_ > kMaxHold) {
        heading_ = plan(s);
        held_ = 0;
        ++stats_.replans;
    }
    ++held_;

    if (heading_ != Dir::kNone) machine.set_button(button_for(static_cast<int>(heading_)), true);
}

void Explorer::report() const {
    const auto& t = stats_;
    lucent::info("explore",
                 "{} frame(s): {} distinct room(s), {} room change(s), {} step(s) taken, "
                 "{} replan(s)",
                 t.frames, t.rooms_seen, t.room_changes, t.steps_taken, t.replans);
    lucent::info("explore",
                 "  not driving: {} frame(s) player parked (dialog/menu/cutscene), {} mid-scroll; "
                 "{} unstick press(es) to get out, {} of them while the game held the input "
                 "(wMainGameState != $00)",
                 t.skip_offscreen, t.skip_scroll, t.unstick_presses, t.unstick_in_menu);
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
