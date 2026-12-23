#!/usr/bin/env bash
# Gate for the ROM extraction pipeline.
#
# Replays each fixture, then checks the data decoded straight from the ROM against the game that
# just ran: the metatile grid against the game's own wRoomTiles, and (where the room sits at scroll
# 0) the rendered background against the picture the machine produced.
#
# Requires the ROM. Without it this exits NON-ZERO saying it checked nothing.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly FFA="${REPO_DIR}/build/ffa"
readonly CHECK="${REPO_DIR}/tools/extract/check_extraction.py"
readonly WORK="${REPO_DIR}/scratch/logs"
readonly KNOWN="${REPO_DIR}/tests/fixtures/known-divergences.json"

die() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "${FFA}" ]] || die "no build at ${FFA} — run: cmake --build build"

ROM="${FFA_ROM:-}"
if [[ -z "${ROM}" && -f "${REPO_DIR}/.env" ]]; then
    ROM="$(sed -n 's/^[[:space:]]*FFA_ROM[[:space:]]*=[[:space:]]*//p' "${REPO_DIR}/.env" | tail -1 | tr -d '"'"'"'')"
fi
for candidate in "${REPO_DIR}/rom.gb" "${REPO_DIR}/ffa.gb"; do
    [[ -n "${ROM}" ]] && break
    [[ -f "${candidate}" ]] && ROM="${candidate}"
done
[[ -n "${ROM}" && -f "${ROM}" ]] || \
    die "no ROM found (checked FFA_ROM, .env, rom.gb, ffa.gb) — CHECKED NOTHING"

mkdir -p "${WORK}"
fail=0
checked=0

# THE BROAD DENOMINATOR, first. The per-fixture pixel check below is the strong one and reaches two
# rooms; this scores the decoder's metatile indices against the grids the GAME loaded on every
# harvested room-visit — 196 visits over 10 maps, including the five template-encoded ones the
# pixel check skips entirely. Advisory here (a divergence can be a runtime script edit, claim C040),
# so it reports and does not gate; a hard failure would be it refusing to compare anything.
echo "=== harvest grid corpus ==="
# The DX image, when one can be produced: harvest rows come from runs on EITHER image and the patch
# relocates some room data to banks the base ROM lacks (issue #47), so a DX row scored against the
# base reports a difference that is neither image being wrong.
# The corpus holds the game's own rooms, so it is never committed: ./scripts/explore.sh records one as you play.
if compgen -G "${REPO_DIR}/scratch/harvest/*.txt" >/dev/null; then
    DXIMG="${WORK}/dx-image.gb"
    "${FFA}" --dx --headless --dump-image "${DXIMG}" --frames 1 >/dev/null 2>&1 || DXIMG=""
    python3 "${REPO_DIR}/tools/extract/check_harvest_grids.py" --rom "${ROM}" \
        ${DXIMG:+--dx-image "${DXIMG}"} --harvest "${REPO_DIR}/scratch/harvest" \
        || die "the harvest grid check refused to run — see above"
else
    echo "  no corpus in scratch/harvest — CHECKED NOTHING here; ./scripts/explore.sh records one"
fi

for fixture in "${REPO_DIR}"/tests/fixtures/*.log; do
    name="$(basename "${fixture}" .log)"
    dump="${WORK}/extract-${name}.txt"
    shot="${WORK}/extract-${name}.png"

    oam="${WORK}/extract-${name}.oam"
    "${FFA}" --headless --replay "${fixture}" --dump-state --screenshot "${shot}" \
             --dump-oam "${oam}" --rom "${ROM}" > "${dump}" 2>&1 \
        || die "replay of ${name} failed — see ${dump}"

    echo
    echo "=== ${name} ==="
    if python3 "${CHECK}" --rom "${ROM}" --state-dump "${dump}" --screenshot "${shot}" \
            --oam "${oam}" --known-divergences "${KNOWN}"; then
        checked=$((checked + 1))
    else
        fail=1
    fi
done

# ── DX COLOUR ──────────────────────────────────────────────────────────────────
# The fixtures above run the BASE ROM, where the renderer falls back to four DMG shades, so until
# this section existed the entire DX colour path sat outside the gate — which is how an expansion
# that was one value below the game on every channel stayed green (issue #56), and how a palette
# sentinel covering 109 rooms sat unchallenged for a month (issue #51).
#
# No replay logs are needed: --goto-script hands the ROM a script and lets its own engine run the
# room load, so any of the 1100 rooms can be reached.
#
# --rom is the DX IMAGE here, not the base ROM. The machine is running the patched image, so the
# tile GRAPHICS have to be decoded from it too; feeding the base ROM's graphics against a DX
# screenshot reports a difference that is neither image being wrong. That mistake cost this section
# its first run (64 differing cells that vanished when the image matched).
#
# THE SIX ROOMS ARE CHOSEN SO THE SET COVERS SIX DISJOINT FAULT CLASSES. No single room can see all
# of them, and that is measured rather than assumed: dx_selftest.py below mutates the decoder one
# fault at a time and prints which fixture rejected which, so this list is a measurement.
#
#   $09 (4,2)  TEMPLATE, CAVE. Both selector tables hold 0 — the SENTINEL. Witnesses the sentinel.
#   $0b (2,2)  TEMPLATE, CAVE. Sentinel on a second map: a rule that is one room's luck fails here.
#   $0c (0,3)  TEMPLATE, CAVE. Sentinel on a third map, third metatile set, third tileset.
#   $07 (1,1)  TEMPLATE, the overworld TITLE map. Sentinel, and a non-cave, so a cave-only belief
#              cannot pass everywhere.
#   $08 (4,4)  TEMPLATE. The tables DISAGREE (attribute $08, palette $20), so this alone rejects
#              taking the block from the attribute table — the issue #53 fault.
#   $0e (2,2)  TEMPLATE. Tables agree ($04) and the block is NOT a sentinel: witnesses the block
#              fetch and the 5-bit expansion with no sentinel reasoning in the picture at all.
#
# Each of the six renders 312 of 320 cells pixel-identical to the machine's own picture, every one
# of the 8 differences under a sprite (the player and the room's chest, which a ROM render
# structurally cannot draw).
#
# Rooms were also picked for DISPLAYING: some rooms come up blank after a warp (map $00 (1,0) and
# (10,9) both do, with LCDC and scroll looking healthy), and a blank capture verifies nothing.
# check_extraction refuses a uniform picture rather than reporting 320 differing cells, so a
# regression into blankness reports as "COMPARED NOTHING" instead of as a decode fault.
#
# ONE CLASS IS KNOWINGLY UNCOVERED, and dx_selftest prints it rather than leaving it implied: the
# `& 0x07` on the per-tile palette index. Bank $12 does hold bytes above 7 (the CGB priority, flip
# and bank flags — 3700 of them over 93 of its 256 pages), but only map $01 (7,5) and map $0f (7,0)
# use tiles that land on one, and neither renders clean for reasons of its own. Until one of them
# does, that mask is unverified by a passing fixture.
if [[ -n "${DXIMG}" ]]; then
    # NOTE ON THE WARP PATH: --goto-script used to run the script AND then synthetically call
    # drawRoomFromMap on top of it (issue #57). Removing that redundant second load fixed the blank
    # rooms and changed what the machine displays, which is why fixtures chosen before that fix no
    # longer passed. The pictures are more faithful now, not less.
    dx_fixtures=()
    for spec in "9:4,2" "b:2,2" "c:0,3" "7:1,1" "8:4,4" "e:2,2"; do
        name="dx-$(echo "${spec}" | tr ':,' '--')"
        dump="${WORK}/extract-${name}.txt"
        shot="${WORK}/extract-${name}.png"
        oam="${WORK}/extract-${name}.oam"
        "${FFA}" --headless --dx --goto "${spec}" --goto-script --dump-state \
                 --screenshot "${shot}" --dump-oam "${oam}" --rom "${ROM}" > "${dump}" 2>&1 \
            || die "the warp to ${spec} failed — see ${dump}"

        echo
        echo "=== ${name} (DX colour) ==="
        if python3 "${CHECK}" --rom "${DXIMG}" --dx-image "${DXIMG}" --state-dump "${dump}" \
                --screenshot "${shot}" --oam "${oam}" --known-divergences "${KNOWN}"; then
            checked=$((checked + 1))
        else
            fail=1
        fi
        dx_fixtures+=("--fixture" "${spec}|${dump}|${shot}|${oam}")
    done

    # ── THE GATE PROVING IT CAN FAIL ─────────────────────────────────────────────
    # Green fixtures prove nothing on their own: this project shipped a gate that stayed green
    # through a colour bug because neither of its fixtures ever rendered a DX pixel. So the decoder
    # is mutated one fault at a time and every required fault class must be REJECTED by the real
    # check_extraction.py, against the machine's own picture. This is what issue #56 asked for.
    echo
    echo "=== DX colour: can this gate fail? ==="
    python3 "${REPO_DIR}/tools/extract/dx_selftest.py" --rom "${DXIMG}" --dx-image "${DXIMG}" \
        "${dx_fixtures[@]}" \
        || die "the DX colour gate could not reject a mutated decoder: the fixtures above are green for a reason that is not extraction"
fi

echo
# Zero fixtures examined must never read as success.
[[ ${checked} -gt 0 ]] || die "no fixtures were checked — CHECKED NOTHING"
[[ ${fail} -eq 0 ]] || die "extraction disagrees with the running game"
echo "OK — ROM extraction agrees with the running game across ${checked} fixture(s)"
