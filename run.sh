#!/usr/bin/env bash
# Play the game in a window, and keep what you did.
#
#   ./run.sh                       play; saves battery + input log on exit
#   ./run.sh --record              also keep a replayable input log (on by default)
#   ./run.sh --replay <log>        replay a recorded session instead of taking input
#   ./run.sh --vanilla             original Game Boy presentation and room transitions
#   ./run.sh --fresh               ignore the existing save and start over
#   ./run.sh -- <any ffa flags>    pass anything else straight through
#
# Everything lands in scratch/ (gitignored):
#   scratch/saves/ffa.sav          battery save — an ordinary .sav, works in any emulator
#   scratch/saves/ffa.state        F5/F9 snapshot slot
#   scratch/saves/session.log      input log, replayable and diffable
#
# In the window: TAB switch view (2D / 3D diorama) · Esc toggle controls · F5 save state ·
# F9 load state · F2 screenshot · P pause · close the window to quit.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly BUILD_DIR="${REPO_DIR}/build-clang"
readonly FFA_CCACHE_DIR="${REPO_DIR}/scratch/ccache"
readonly SAVE_DIR="${REPO_DIR}/scratch/saves"

die() { echo "error: $*" >&2; exit 1; }

fresh=0
gameplay=enhanced
passthrough=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --fresh)  fresh=1; shift ;;
        --vanilla) gameplay=vanilla; shift ;;
        --)       shift; passthrough+=("$@"); break ;;
        *)        passthrough+=("$1"); shift ;;
    esac
done

# --- build if needed -------------------------------------------------------------------------------
if [[ ! -x "${BUILD_DIR}/ffa" ]]; then
    echo "no build yet — configuring"
    [[ -f "${REPO_DIR}/third_party/SameBoy/Core/gb.c" ]] || \
        die "submodules missing — run: git submodule update --init --recursive"
    command -v rgbasm >/dev/null 2>&1 || [[ -x "${REPO_DIR}/scratch/bin/rgbasm" ]] || \
        "${REPO_DIR}/scripts/build-rom.sh"
    CXX=clang++ cmake -S "${REPO_DIR}" -B "${BUILD_DIR}" -G Ninja >/dev/null
fi
CCACHE_DIR="${FFA_CCACHE_DIR}" cmake --build "${BUILD_DIR}" -j"$(nproc)" >/dev/null || die "build failed"

# The symbol table is what makes --dump-state and the native overrides work. Absent, the game still
# runs — so this is a warning with the fix attached, not a hard stop.
if [[ ! -f "${REPO_DIR}/third_party/FFA-Disassembly/rom.sym" ]]; then
    echo "note: no rom.sym yet (state view will be unavailable) — run ./scripts/build-rom.sh"
fi

mkdir -p "${SAVE_DIR}" "${REPO_DIR}/scratch/screenshots"

# The connected terrain cache is derived only from the player's FFA ROM. It carries no ROM bytes
# and is regenerated so stale topology cannot survive a changed source image or generator.
"${REPO_DIR}/tools/generate_ffa_world_terrain.py" || die "FFA terrain generation failed"

readonly SAV="${SAVE_DIR}/ffa.sav"
readonly STATE="${SAVE_DIR}/ffa.state"
readonly LOG="${SAVE_DIR}/session-$(date +%Y%m%d-%H%M%S).log"

# The current product is the coloured HD-2D view. These are required launch semantics, not
# defaults that arbitrary passthrough arguments can accidentally replace.
args=(--scale 4 --dx --gameplay "${gameplay}" --save-sav "${SAV}" --save-state "${STATE}")

# Resume from the existing save unless asked not to. A save you did not mean to keep is far more
# annoying than one you have to opt back into.
if [[ ${fresh} -eq 1 ]]; then
    echo "starting fresh (existing save left untouched at ${SAV})"
elif [[ -f "${SAV}" ]]; then
    echo "resuming from ${SAV}  — choose CONTINUE on the title screen"
    args+=(--load-sav "${SAV}")
fi

# Record by default: a session that turns out to be interesting is worth replaying, and deciding
# that afterwards is impossible if it was not recorded.
if [[ ! " ${passthrough[*]-} " =~ " --replay " ]]; then
    args+=(--record "${LOG}")
fi

echo
exec "${BUILD_DIR}/ffa" "${args[@]}" ${passthrough[@]+"${passthrough[@]}"}
