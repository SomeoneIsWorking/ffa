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
DXIMG="${WORK}/dx-image.gb"
"${FFA}" --dx --headless --dump-image "${DXIMG}" --frames 1 >/dev/null 2>&1 || DXIMG=""
python3 "${REPO_DIR}/tools/extract/check_harvest_grids.py" --rom "${ROM}" \
    ${DXIMG:+--dx-image "${DXIMG}"} \
    --harvest "${REPO_DIR}/scratch/harvest" --harvest "${REPO_DIR}/tests/fixtures" \
    || die "the harvest grid check refused to run — see above"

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
# that was one value below the game on every channel stayed green (issue #56).
#
# No replay logs are needed: --goto-script hands the ROM a script and lets its own engine run the
# six-step room load, so any of the 1100 rooms can be reached.
#
# --rom is the DX IMAGE here, not the base ROM. The machine is running the patched image, so the
# tile GRAPHICS have to be decoded from it too; feeding the base ROM's graphics against a DX
# screenshot reports a difference that is neither image being wrong. That mistake cost this section
# its first run (64 differing cells that vanished when the image matched), and it is the same trap
# the harvest-grid check above already warns about.
#
# The rooms are chosen so each can fail for a DIFFERENT reason, and so that both encodings appear:
#
#   $09 (4,2)  TEMPLATE. Palette selector 0 — the SENTINEL meaning block $1f. Read literally it
#              renders white-on-black, which is what issue #51 was written about.
#   $08 (4,4)  TEMPLATE. Attribute selector 8 but palette selector 32: the two tables DISAGREE, the
#              divergence issue #53 turned on.
#   $00 (5,5)  RLE, overworld. Tables disagree again (1 vs 26), different tileset, different block.
#
# Rooms were also picked for DISPLAYING: several rooms come up blank after a warp (map $00 (1,0)
# and (10,9) both do, with LCDC and scroll looking healthy), and a blank capture can verify nothing.
# check_extraction refuses a uniform picture rather than reporting 320 differing cells, so a
# regression into blankness reports as "COMPARED NOTHING" instead of as a decode fault.
if [[ -n "${DXIMG}" ]]; then
    # ONE fixture, not three, and the two that were removed are recorded rather than quietly
    # dropped (issue #56 reopened):
    #   $09 (4,2) is a SENTINEL room. Through the fixed warp path — see below — the game programmes
    #             block 234, not the $1f the sentinel rule predicts, so the rule is unverified and
    #             a fixture asserting it would gate a belief rather than a fact.
    #   $00 (5,5) shows the STATUS WINDOW over the bottom rows after a clean script load. The ROM
    #             render draws terrain there and the machine draws the HUD, so 72 cells differ for
    #             a reason that is not extraction. check_extraction needs to exclude rows at/below
    #             WY when the window is enabled before this room can be a fixture.
    # $08 (4,4) stays because it is the discriminating one: mutation testing showed it, and it
    # alone, rejects taking the palette from the attribute table.
    #
    # THE WARP PATH CHANGED under these fixtures: --goto-script used to run the script AND then
    # synthetically call drawRoomFromMap on top of it. Removing that redundant second load fixed
    # the blank rooms and also changed what the machine displays, which is why fixtures that passed
    # before now fail. The pictures are more faithful now, not less.
    for spec in "8:4,4"; do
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
    done
else
    die "no DX image could be produced, so the DX colour path was NOT checked — and this gate does
not pass on the base ROM alone (issue #56)"
fi

echo
# Zero fixtures examined must never read as success.
[[ ${checked} -gt 0 ]] || die "no fixtures were checked — CHECKED NOTHING"
[[ ${fail} -eq 0 ]] || die "extraction disagrees with the running game"
echo "OK — ROM extraction agrees with the running game across ${checked} fixture(s)"
