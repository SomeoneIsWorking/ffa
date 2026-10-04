#include "probe/session_checks.h"

#include "lucent/log.h"

namespace ffa::probe {

// Cross-check: the entity table lives in WRAM and is maintained by the game's logic; OAM is written
// by the game's own sprite code from that same table. They are produced by different code paths, so
// agreement between them is real evidence that the struct offsets are right — whereas reading the
// table and then believing it proves nothing.
//
// Reported as numbers, always, including the denominator. "No mismatches" out of zero comparisons is
// the failure this is meant to catch, not a pass.
void cross_check_against_oam(const game::Snapshot& s, std::span<const std::uint8_t> oam) {
    int visible_sprites = 0;
    for (std::size_t i = 0; i + 3 < oam.size(); i += 4) {
        if (oam[i] != 0 && oam[i] < 160) ++visible_sprites;
    }

    int matched = 0, compared = 0, worst = 0;
    for (const auto& e : s.entities) {
        // Only entities actually on screen can have sprites. Comparing parked slots at (248,0)
        // guarantees mismatches and buries the signal.
        if (!e.onscreen()) continue;
        ++compared;
        // OAM stores screen position biased by (+8, +16).
        int best = 1000;
        for (std::size_t i = 0; i + 3 < oam.size(); i += 4) {
            if (oam[i] == 0 || oam[i] >= 160) continue;
            const int dy = static_cast<int>(oam[i]) - 16 - static_cast<int>(e.y);
            const int dx = static_cast<int>(oam[i + 1]) - 8 - static_cast<int>(e.x);
            best         = std::min(best, std::abs(dx) + std::abs(dy));
        }
        if (best <= 16) ++matched;
        if (best < 1000) worst = std::max(worst, best);
    }

    lucent::info("state",
                 "OAM cross-check: {} on-screen entities ({} slots in use) vs {} visible sprites — "
                 "{}/{} matched within 16px (worst {}px)",
                 compared, s.active_entity_count(), visible_sprites, matched, compared, worst);
    if (compared == 0) {
        lucent::warn("state", "  nothing was compared: no active entities. This check proves NOTHING here — "
                              "it needs a running room with entities in it.");
    } else if (visible_sprites == 0) {
        lucent::warn("state", "  OAM is empty, so every comparison was vacuous. Sprites may be off, or the "
                              "machine may be mid-transition.");
    }
}

// Walks the player around so rooms can be collected without a human at the controls.
//
// Deliberately dumb: it picks a direction from a fixed pseudo-random sequence and holds it long
// enough to cross a room boundary or step through a doorway. The goal is COVERAGE of whatever is
// reachable, not a route — anything it fails to reach simply is not harvested, and the harvest
// reports how many rooms it got so the shortfall is visible rather than assumed away.
//
// The sequence is a deterministic LCG keyed on the segment number, so a harvest run reproduces.
void apply_wander(gb::Machine& m, int frame, int seed) {
    using B                    = gb::Button;
    static constexpr B kDirs[] = {B::kUp, B::kRight, B::kDown, B::kLeft};

    // PROLOGUE: hold each direction, one at a time, for long enough to cross a whole room.
    // A starting room usually has exactly one exit, and simply leaning on a direction finds it —
    // that is how a person leaves a house. The lawnmower below is good at combing an open area but
    // bad at this: measured, six seeded 60k-frame sweeps never escaped one interior, because the
    // sweep's first sideways step takes the player off the door column and it never returns.
    constexpr int kProbe = 800;
    if (frame < kProbe * 4) {
        const auto dir = kDirs[(frame / kProbe + seed) % 4];
        for (const auto b : kDirs) m.set_button(b, b == dir);
        m.set_button(B::kA, (frame % kProbe) > kProbe - 40 && (frame % 8) < 4);
        return;
    }
    const int after = frame - kProbe * 4;

    // Then a lawnmower, not a random walk: sweeping vertically while stepping sideways covers every
    // column, where random direction changes wander off and never come back.
    constexpr int kLong = 190;
    constexpr int kStep = 22;
    constexpr int kGap  = 14;

    const int cycle = kLong + kGap + kStep + kGap;
    const int n     = after / cycle + seed * 3;
    const int phase = after % cycle;

    const B vertical = ((n / (6 + seed % 5)) % 2 == 0) ? B::kDown : B::kUp;
    const B sideways = ((n / (12 + seed % 7)) % 2 == 0) ? B::kRight : B::kLeft;

    B held   = B::kA;
    bool any = false;
    if (phase < kLong) {
        held = vertical;
        any  = true;
    } else if (phase >= kLong + kGap && phase < kLong + kGap + kStep) {
        held = sideways;
        any  = true;
    }
    for (const auto b : kDirs) m.set_button(b, any && b == held);
    m.set_button(B::kA, phase == kLong + 4 || phase == cycle - 6);
}

} // namespace ffa::probe
