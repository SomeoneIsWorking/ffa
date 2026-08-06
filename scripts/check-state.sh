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
readonly FIXTURE_ROOM="${REPO_DIR}/tests/fixtures/ingame.log"
readonly FIXTURE_ENEMIES="${REPO_DIR}/tests/fixtures/enemies.log"
readonly OUT="${REPO_DIR}/scratch/logs/check-state.log"

die() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "${FFA}" ]] || die "no build at ${FFA} — run: cmake --build build"
[[ -f "${FIXTURE_ROOM}" ]] || die "missing fixture ${FIXTURE_ROOM}"
[[ -f "${FIXTURE_ENEMIES}" ]] || die "missing fixture ${FIXTURE_ENEMIES}"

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

fail=0
run_fixture() {  # run_fixture <name> <log>
    local name="$1" log="$2" out="${OUT%.log}-${1}.log"
    "${FFA}" --headless --replay "${log}" --dump-state --rom "${ROM}" > "${out}" 2>&1 \
        || die "the ${name} replay failed — see ${out}"
    echo
    echo "--- ${name} ---"
    grep -E 'room: map|entities:|OAM cross-check' "${out}" || true
    OUT_CURRENT="${out}"
}

expect() {  # expect <description> <grep-pattern>
    if grep -qE "$2" "${OUT_CURRENT}"; then
        echo "  ok    $1"
    else
        echo "  FAIL  $1  (pattern: $2)"
        fail=1
    fi
}

# A gate that can only ever pass is worthless: if nothing was on screen the OAM comparison was
# vacuous, and "no mismatches" would be a lie.
refuse_vacuous() {
    grep -qE 'OAM cross-check: 0 on-screen' "${OUT_CURRENT}" && \
        die "${1}: nothing was on screen, so the OAM check compared NOTHING"
    return 0
}

# --- fixture 1: an interior room, player only -------------------------------------------------
run_fixture room "${FIXTURE_ROOM}"
expect "lands on map \$01 room (4,7)"          'room: map \$01 at \(4,7\)'
expect "player has the starting stats"          'HP 19/19  MP 6/6  L1'
expect "player is slot 4 with collision \$c9"   'player slot 4 carries the expected collision byte'
expect "exactly one entity on screen"           'entities: [0-9]+ of 20 slots in use, 1 on screen'
expect "it matches a real sprite"               'OAM cross-check: 1 on-screen entities .* 1/1 matched'
refuse_vacuous room

# --- fixture 2: outdoors with enemies ------------------------------------------------------------
# This is the one that verifies NON-player entity slots. Without it the entity table is only ever
# checked against a single object, which proves very little about the struct layout.
run_fixture enemies "${FIXTURE_ENEMIES}"
expect "lands on map \$00 room (6,6)"          'room: map \$00 at \(6,6\)'
expect "player took damage (HP 10/19)"          'HP 10/19'
expect "player is slot 4 with collision \$c9"   'player slot 4 carries the expected collision byte'
expect "six entities on screen"                 'entities: [0-9]+ of 20 slots in use, 6 on screen'
expect "ALL six match real sprites"             'OAM cross-check: 6 on-screen entities .* 6/6 matched'
refuse_vacuous enemies

echo
[[ ${fail} -eq 0 ]] || die "state view does not match the game — see ${OUT%.log}-*.log"
echo "OK — state view agrees with the running game across 2 fixtures (7 entities total)"
