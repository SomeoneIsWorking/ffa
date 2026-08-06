#!/usr/bin/env bash
# Play, and have the port record the world as you go.
#
#   ./scripts/explore.sh            play the base ROM from your save state
#   ./scripts/explore.sh --dx       play the DX colour image (also records per-metatile palettes)
#   ./scripts/explore.sh --fresh    start from a cold boot instead of a save state
#
# Every distinct room you walk into is written to scratch/harvest/<name>.txt: the map, the room
# coordinates, and the 80 metatile indices the game loaded. On the DX image it also records which
# colour palette each cell is drawn with, which is the only place per-metatile colour exists.
#
# This beats the automated wander by a wide margin. A person finds a room's exit in seconds; the
# sweep once combed one interior for 60,000 frames without leaving it. Walk anywhere new — towns,
# houses, caves, dungeons — and the unusual rooms are worth more than the common ones.
#
# In the window: TAB switch view (2D / 3D diorama) · F5 save state · F9 load state ·
# F2 screenshot · P pause · Esc quit.
# The harvest is written when you quit, so quit with Esc rather than killing the window.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD_DIR="${REPO_DIR}/build"
readonly SAVE_DIR="${REPO_DIR}/scratch/saves"
readonly OUT_DIR="${REPO_DIR}/scratch/harvest"

die() { echo "error: $*" >&2; exit 1; }

dx=0
fresh=0
passthrough=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dx)    dx=1; shift ;;
        --fresh) fresh=1; shift ;;
        --)      shift; passthrough+=("$@"); break ;;
        *)       passthrough+=("$1"); shift ;;
    esac
done

[[ -x "${BUILD_DIR}/ffa" ]] || cmake --build "${BUILD_DIR}" -j"$(nproc)" >/dev/null || die "build failed"
[[ -f "${REPO_DIR}/third_party/FFA-Disassembly/rom.sym" ]] || \
    die "no rom.sym — run ./scripts/build-rom.sh first (harvesting needs the symbol table)"

mkdir -p "${OUT_DIR}" "${SAVE_DIR}" "${REPO_DIR}/scratch/screenshots"

stamp="$(date +%Y%m%d-%H%M%S)"
args=(--scale 4 --record "${SAVE_DIR}/explore-${stamp}.log")

if [[ ${dx} -eq 1 ]]; then
    args+=(--dx --harvest "${OUT_DIR}/dx-${stamp}.txt")
    state="${SAVE_DIR}/dx.state"
    echo "DX colour image — per-metatile palettes will be recorded too."
else
    args+=(--harvest "${OUT_DIR}/base-${stamp}.txt")
    state="${SAVE_DIR}/ffa.state"
fi

# A save state is model-specific: a DMG state cannot be loaded on the CGB the DX image needs, and
# vice versa. Say so rather than failing obscurely.
if [[ ${fresh} -eq 1 ]]; then
    echo "starting from a cold boot"
elif [[ -f "${state}" ]]; then
    echo "resuming from $(basename "${state}")"
    args+=(--load-state "${state}" --save-state "${state}")
else
    echo "no ${state} yet — starting from a cold boot; press F5 in-game to make one"
    args+=(--save-state "${state}")
fi

echo
echo "Walk into as many DIFFERENT rooms as you can — towns, houses, caves, dungeons."
echo "Quit with Esc so the harvest gets written."
echo
exec "${BUILD_DIR}/ffa" "${args[@]}" ${passthrough[@]+"${passthrough[@]}"}
