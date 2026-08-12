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

echo
# Zero fixtures examined must never read as success.
[[ ${checked} -gt 0 ]] || die "no fixtures were checked — CHECKED NOTHING"
[[ ${fail} -eq 0 ]] || die "extraction disagrees with the running game"
echo "OK — ROM extraction agrees with the running game across ${checked} fixture(s)"
