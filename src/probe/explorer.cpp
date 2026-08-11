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
        case world::Passability::kDoorDependent:
            // getDoorStatus is unread, so this covers both walls and doorways. Optimistic near the
            // room edge (where doors are) and pessimistic inside it. This is a PATHING heuristic,
            // not a claim about the rule — observation corrects it either way.
            return d <= 1 || d >= 14 || e <= 1 || e >= 18;
    }
    return false;
}

Explorer::Dir Explorer::choose(const game::Snapshot& s) {
    const auto& p = s.player_entity();
    const int base_d = (p.y >> 3) - 2 + 1;   // the chain in world/collision.h, minus the heading step
    const int base_e = (p.x >> 3) - 1;
    const std::uint32_t rk = room_key(s.room);

    // Prefer a heading that leaves the room toward somewhere unvisited, then any heading that is
    // walkable and not already ruled out, then anything at all.
    std::array<int, 4> order{0, 1, 2, 3};
    // Rotate the preference so the explorer does not always try east first and grind on one wall.
    const int spin = static_cast<int>((rng_ >> 16) & 3);
    for (int i = 0; i < 4; ++i) order[i] = (i + spin) & 3;

    Dir best = Dir::kNone;
    int best_score = -1;
    for (int dir : order) {
        const int d = base_d + kDy[dir];
        const int e = base_e + kDx[dir];
        const std::uint64_t key = (static_cast<std::uint64_t>(rk) << 24) |
                                  (static_cast<std::uint64_t>(base_d & 31) << 12) |
                                  (static_cast<std::uint64_t>(base_e & 31) << 4) | dir;
        if (blocked_.count(key)) continue;
        if (!walkable(s, d, e)) continue;

        int score = 1;
        // Heading toward the edge of the room is how you leave it; leaving toward a room nobody has
        // seen is the whole point.
        const bool toward_edge = (dir == 0 && e >= 16) || (dir == 1 && e <= 3) ||
                                 (dir == 2 && d <= 3) || (dir == 3 && d >= 12);
        if (toward_edge) {
            score = 2;
            const int nx = s.room.x + (dir == 0 ? 1 : dir == 1 ? -1 : 0);
            const int ny = s.room.y + (dir == 3 ? 1 : dir == 2 ? -1 : 0);
            if (nx >= 0 && ny >= 0) {
                const std::uint32_t nk = static_cast<std::uint32_t>(s.room.map) << 16 |
                                         static_cast<std::uint32_t>(nx) << 8 |
                                         static_cast<std::uint32_t>(ny);
                if (!visited_rooms_.count(nk)) score = 3;
            }
        }
        // Never immediately walk back through the doorway you just came out of. Without this the
        // explorer oscillates between two rooms forever: it enters B, the edge it came from is the
        // nearest one, and A is "a neighbour" so it scores as well as anywhere else. 12 room
        // changes across 2 distinct rooms is what that looks like.
        if (dir == static_cast<int>(came_from_)) score = 0;
        if (score > best_score) { best_score = score; best = static_cast<Dir>(dir); }
    }
    if (best != Dir::kNone) return best;

    // THE RULE IS A PRIOR, NOT A GATE. getDoorStatus is unread, so kDoorDependent covers 1040 of
    // 1864 metatiles — including ordinary floor in plenty of rooms. Refusing to move when the rule
    // has no opinion left the explorer re-planning every single frame and going nowhere. So when
    // nothing scores, pick any direction observation has not already ruled out and let the stuck
    // detector prune it. Moving and being wrong teaches something; standing still teaches nothing.
    for (int i = 0; i < 4; ++i) {
        const int dir = order[i];
        const std::uint64_t key = (static_cast<std::uint64_t>(rk) << 24) |
                                  (static_cast<std::uint64_t>(base_d & 31) << 12) |
                                  (static_cast<std::uint64_t>(base_e & 31) << 4) | dir;
        if (!blocked_.count(key)) return static_cast<Dir>(dir);
    }
    // Every direction here is exhausted; clear this spot's memory so the explorer can try again
    // rather than freezing on a cell it has fully condemned.
    for (int dir = 0; dir < 4; ++dir) {
        blocked_.erase((static_cast<std::uint64_t>(rk) << 24) |
                       (static_cast<std::uint64_t>(base_d & 31) << 12) |
                       (static_cast<std::uint64_t>(base_e & 31) << 4) | dir);
    }
    return static_cast<Dir>(order[0]);
}

void Explorer::step(gb::Machine& machine, const game::Snapshot& s) {
    ++stats_.frames;
    rng_ = rng_ * 1664525u + 1013904223u;

    const auto& p = s.player_entity();
    for (int i = 0; i < 4; ++i) machine.set_button(button_for(i), false);
    machine.set_button(gb::Button::kA, false);
    machine.set_button(gb::Button::kStart, false);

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
            if (off_frames_ > 30) {
                const int phase = (off_frames_ / 8) % 8;
                if (phase == 0) machine.set_button(gb::Button::kA, true);
                else if (phase == 4) machine.set_button(gb::Button::kStart, true);
                if (off_frames_ % 8 == 0) ++stats_.unstick_presses;
            }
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
    if (still_ > 90) {
        const int phase = (still_ / 8) % 8;
        if (phase == 0) machine.set_button(gb::Button::kA, true);
        else if (phase == 4) machine.set_button(gb::Button::kStart, true);
        if (still_ % 8 == 0) ++stats_.unstick_presses;
    }

    last_x_ = p.x;
    last_y_ = p.y;

    // Re-plan when there is no heading, or periodically so a long corridor does not become a rut.
    constexpr int kMaxHold = 96;
    if (heading_ == Dir::kNone || held_ > kMaxHold) {
        heading_ = choose(s);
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
                 "{} A/START press(es) to get out",
                 t.skip_offscreen, t.skip_scroll, t.unstick_presses);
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
