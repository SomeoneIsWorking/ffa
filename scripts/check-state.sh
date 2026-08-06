#!/usr/bin/env bash
# End-to-end gate for the native state view.
#
# Replays a recorded play session on the real ROM and asserts that what the state view reports about
# the world agrees with what the game itself produced. The load-bearing check is the OAM one: the
# entity table lives in WRAM, the sprites are written by the game's own sprite code, and the two
# reach the screen by different paths — so agreement is evidence, whereas reading the table and
# believing it is not.
#
# Requires the ROM. Without it the script exits NON-ZERO saying it verified nothing, because a gate
# that silently passes when it could not run is worse than no gate.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly FFA="${REPO_DIR}/build/ffa"
readonly FIXTURE="${REPO_DIR}/tests/fixtures/ingame.log"
readonly OUT="${REPO_DIR}/scratch/logs/check-state.log"

die() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "${FFA}" ]] || die "no build at ${FFA} — run: cmake --build build"
[[ -f "${FIXTURE}" ]] || die "missing fixture ${FIXTURE}"

# The ROM: env, .env, or a drop-in. Same rules the game itself uses.
ROM="${FFA_ROM:-}"
if [[ -z "${ROM}" && -f "${REPO_DIR}/.env" ]]; then
    ROM="$(sed -n 's/^[[:space:]]*FFA_ROM[[:space:]]*=[[:space:]]*//p' "${REPO_DIR}/.env" | tail -1 | tr -d '"'"'"'')"
fi
for candidate in "${REPO_DIR}/rom.gb" "${REPO_DIR}/ffa.gb"; do
    [[ -n "${ROM}" ]] && break
    [[ -f "${candidate}" ]] && ROM="${candidate}"
done
[[ -n "${ROM}" && -f "${ROM}" ]] || \
    die "no ROM found (checked FFA_ROM, .env, rom.gb, ffa.gb) — VERIFIED NOTHING"

[[ -f "${REPO_DIR}/third_party/FFA-Disassembly/rom.sym" ]] || \
    die "no rom.sym — run ./scripts/build-rom.sh first; VERIFIED NOTHING"

mkdir -p "$(dirname "${OUT}")"
"${FFA}" --headless --replay "${FIXTURE}" --dump-state --rom "${ROM}" > "${OUT}" 2>&1 \
    || die "the replay run itself failed — see ${OUT}"

echo "--- what the state view reported ---"
grep -E 'mainState|room: map|entities:|OAM cross-check' "${OUT}" || true
echo "------------------------------------"

fail=0
expect() {  # expect <description> <grep-pattern>
    if grep -qE "$2" "${OUT}"; then
        echo "  ok    $1"
    else
        echo "  FAIL  $1"
        fail=1
    fi
}

# The session ends in a specific room with the player in a specific place. If the replay diverges,
# these stop matching — which is the point.
expect "replay lands on map \$01 room (4,7)"     'room: map \$01 at \(4,7\)'
expect "player stats are the starting ones"      'HP 19/19  MP 6/6  L1'
expect "player object is slot 4 with \$c9"       'player slot 4 carries the expected collision byte'
expect "exactly one entity is on screen"         'entities: [0-9]+ of 20 slots in use, 1 on screen'
expect "that entity matches a real sprite"       'OAM cross-check: 1 on-screen entities .* 1/1 matched'

# Guard against the check passing vacuously: 0/0 matched would satisfy a naive "no mismatches" test.
grep -qE 'OAM cross-check: 0 on-screen' "${OUT}" && \
    die "nothing was on screen, so the OAM check compared NOTHING"

[[ ${fail} -eq 0 ]] || die "state view does not match the game — see ${OUT}"
echo "OK — state view agrees with the running game"
