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
    tested=$(echo "${out}" | sed -n 's/.*EXACT (the guest.s own inputs and the guest.s own answer): \([0-9]*\) player.*/\1/p')
    half=$(echo "${out}" | sed -n 's/.*Land branches reached: [0-9]* open, \([0-9]*\) half-tile.*/\1/p')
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
    echo "FAIL: the game made 0 player calls to checkTileCollision across every log."
    echo "      This gate proved NOTHING — it is not a pass."
    exit 1
fi
echo "PASS: ${total_tested} call(s) the game itself made to checkTileCollision, evaluated on its"
echo "      own inputs against its own answer, 0 disagreements."
echo
if [[ "${total_half}" -eq 0 ]]; then
    echo
    echo "  BUT: 0 of these fixture calls touched a half-tile cell, so within THIS gate the SECOND"
    echo "  STAGE (bank00:\$1a0b) is still covered by the unit tests only."
    echo
    echo "  The old advice here was 'record a session that walks over \$10/\$20 terrain', and it was"
    echo "  incomplete: --explore will never walk there. The planner REFUSES a half-tile cell, so"
    echo "  the game is never asked, so the branch stays unevidenced — a self-fulfilling blind spot."
    echo "  Use --exercise-parity, which steps onto it on purpose. That HAS been run and the second"
    echo "  stage IS verified against real play (claim C045): 149 half-tile call(s) of 1696, all"
    echo "  agreeing. It is not in this gate only because a fixture must replay from a COLD BOOT"
    echo "  (issue #15) and the explorer cannot clear name entry (issue #6), so the durable fixture"
    echo "  needs a human-recorded session. Reproduce the evidence now with:"
    echo
    echo "    ./build/ffa --dx --headless --load-state <state> --explore --frames 8000 \\"
    echo "                --check-collision --exercise-parity"
    echo
    echo "  'python3 tools/collision_classes.py' names the rooms and the exact metatile coordinates,"
    echo "  ranked by the PAIR positions the rule actually evaluates rather than by metatile count."
fi
