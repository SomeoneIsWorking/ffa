#!/usr/bin/env bash
# The gate for the tile-collision rule: replay recorded sessions of real play and require that
# every move the GAME made is a move src/world/collision.h permits.
#
#   ./scripts/check-collision.sh              both fixtures
#   ./scripts/check-collision.sh <log>        one log
#
# The rule in src/world/collision.cpp is a transcription of checkTileCollision (bank00:$190f) with
# an address beside every branch. This is what makes it more than a transcription: the listing
# could have been misread, the coordinate chain could be assembled wrong, and neither the unit
# tests nor a careful re-reading would notice. Real play would.
#
# ONE-DIRECTIONAL ON PURPOSE. A move the game made and the rule forbids is a hard falsification.
# The converse is not tested, because "the player did not move" has confounders this cannot see:
# no input, the playfield boundary, another object in the way. See src/probe/collision_check.h.
#
# WHAT A PASS HERE DOES NOT SAY. The half-tile branches ($10/$20 land, $40/$80 water) are ~7% of
# metatiles, so a session can pass without touching one — the run reports how many it reached and
# warns when that is zero. `python3 tools/collision_classes.py` lists which maps hold that terrain.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly FFA="${REPO_DIR}/build/ffa"

die() { echo "error: $*" >&2; exit 1; }

[[ -x "${FFA}" ]] || die "no build at ${FFA} — cmake --build build"
[[ -f "${REPO_DIR}/third_party/FFA-Disassembly/rom.sym" ]] || \
    die "no rom.sym — run ./scripts/build-rom.sh (the gate needs the symbol table)"

logs=()
if [[ $# -ge 1 ]]; then
    logs+=("$1")
else
    logs+=("tests/fixtures/ingame.log" "tests/fixtures/enemies.log")
fi

total_tested=0
total_half=0
failed=0
vacuous=0
forbade=0
for log in "${logs[@]}"; do
    path="${log}"; [[ -f "${REPO_DIR}/${log}" ]] && path="${REPO_DIR}/${log}"
    [[ -f "${path}" ]] || die "no such input log: ${log}"
    # Replay the WHOLE log: stopping early would shrink the denominator while still reporting a pass.
    last=$(awk '/^[0-9]/ {n=$1} END {print n+120}' "${path}")

    echo "── ${log}: ${last} frames"
    out=$("${FFA}" --headless --replay "${path}" --frames "${last}" --check-collision 2>&1) || failed=1
    echo "${out}" | grep -E '^\[probe' || true
    if echo "${out}" | grep -q CONTRADICTION; then vacuous=1; fi
    if echo "${out}" | grep -q "the rule says BLOCKED"; then forbade=1; fi
    tested=$(echo "${out}" | sed -n 's/.*collision check: [0-9]* frame(s) offered, \([0-9]*\) move(s) tested.*/\1/p')
    half=$(echo "${out}" | sed -n 's/.*branch reached: [0-9]* open, \([0-9]*\) half-tile.*/\1/p')
    total_tested=$(( total_tested + ${tested:-0} ))
    total_half=$(( total_half + ${half:-0} ))
done

echo
if [[ "${failed}" != "0" ]]; then
    if [[ "${forbade}" != "0" ]]; then
        echo "FAIL: the game made a move the rule forbids. Either the transcription in"
        echo "      src/world/collision.cpp is wrong or the coordinate chain feeding it is."
    fi
    if [[ "${vacuous}" != "0" ]]; then
        echo "FAIL: a fixture's 'agreements' are VACUOUS — this probe counted moves as tested on"
        echo "      frames where the game made no player call to checkTileCollision at all, so the"
        echo "      player was moved by something other than the movement routine (a script, a"
        echo "      warp, knockback). Those are not evidence about the tile rule and must not be"
        echo "      counted. Fix the probe's frame selection, not the rule."
    fi
    if [[ "${forbade}" == "0" && "${vacuous}" == "0" ]]; then
        echo "FAIL: a run exited non-zero without a recognised reason — read the [probe] lines."
    fi
    exit 1
fi
# Zero moves tested is the vacuous pass this gate exists to refuse.
if [[ "${total_tested}" -eq 0 ]]; then
    echo "FAIL: 0 moves were tested across every log. This gate proved NOTHING."
    exit 1
fi
echo "PASS: ${total_tested} move(s) the game made, 0 that the rule forbids."
echo
echo "  READ THIS BEFORE CITING THE NUMBER ABOVE. This gate's coordinate reconstruction is"
echo "  DISTRUSTED (instrument I006, claim C027). It infers the movement direction from the"
echo "  observed position delta, but the guest's movement byte carries several direction bits"
echo "  at once and the dispatcher picks one by priority E>W>N>S — so the probe can test a cell"
echo "  the game never evaluated, and an agreement about the wrong cell is not an agreement."
echo "  A PASS here is a change detector, not verification. The gate still discriminates: it"
echo "  rejected the old one-stage rule (26 disagreements) and a wrong door implementation (17)."
echo "  FIX FIRST: take the direction from the guest's own byte, then re-run against both classes."
if [[ "${total_half}" -eq 0 ]]; then
    echo
    echo "  BUT: 0 of them crossed a half-tile cell, so the SECOND STAGE (bank00:\$1a0b) is"
    echo "  covered by the unit tests only, not by real play. This gate currently verifies the"
    echo "  coordinate chain and the first stage. Record a session that walks over \$10/\$20"
    echo "  terrain — 'python3 tools/collision_classes.py' says where it is — and add it as a"
    echo "  fixture. Until then, do NOT call this step re-verified."
fi
