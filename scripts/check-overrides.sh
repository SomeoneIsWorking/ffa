#!/usr/bin/env bash
# The gate for native overrides: run every native body BESIDE the routine it replaces, over a
# recorded session of real play, and require that they agree on every call.
#
#   ./scripts/check-overrides.sh              both fixtures, every routine
#   ./scripts/check-overrides.sh <log> [n]    one log, n frames
#
# This proves a body computes what the ROM computes. It does NOT prove an override is transparent
# when switched ON — replacing a routine changes its cycle count, and this game's frame is partly
# gated on rLY, so the world diverges (claim C023, issue #35). Verify is the correctness gate;
# transparency is a separate question with a separate answer.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly FFA="${REPO_DIR}/build/ffa"

die() { echo "error: $*" >&2; exit 1; }

[[ -x "${FFA}" ]] || die "no build at ${FFA} — cmake --build build"
[[ -f "${REPO_DIR}/third_party/FFA-Disassembly/rom.sym" ]] || \
    die "no rom.sym — run ./scripts/build-rom.sh (the gate needs the symbol table)"

runs=()
if [[ $# -ge 1 ]]; then
    runs+=("$1:${2:-0}")
else
    runs+=("tests/fixtures/ingame.log:0" "tests/fixtures/enemies.log:0")
fi

total_compared=0
failed=0
for spec in "${runs[@]}"; do
    log="${spec%:*}"
    frames="${spec##*:}"
    [[ -f "${REPO_DIR}/${log}" || -f "${log}" ]] || die "no such input log: ${log}"
    path="${log}"; [[ -f "${REPO_DIR}/${log}" ]] && path="${REPO_DIR}/${log}"

    # Replay the WHOLE log unless a frame count was given: a run that stops early tests only the
    # beginning of the session and would report a smaller denominator as if it were the whole one.
    if [[ "${frames}" == "0" ]]; then
        last=$(awk '/^[0-9]/ {n=$1} END {print n+120}' "${path}")
    else
        last="${frames}"
    fi

    echo "── ${log}: ${last} frames, every override in verify"
    out=$("${FFA}" --headless --replay "${path}" --frames "${last}" --override '*=verify' 2>&1) || failed=1
    echo "${out}" | grep -E '^\[hooks' || true
    compared=$(echo "${out}" | sed -n 's/.*VERIFY, [0-9]* call(s) entered, \([0-9]*\) compared.*/\1/p' | awk '{s+=$1} END {print s+0}')
    total_compared=$(( total_compared + compared ))
done

echo
if [[ "${failed}" != "0" ]]; then
    echo "FAIL: a native body disagreed with the ROM it replaces."
    exit 1
fi
# Zero mismatches out of zero calls is the vacuous pass this gate exists to catch.
if [[ "${total_compared}" -eq 0 ]]; then
    echo "FAIL: 0 calls were compared across every log. This gate proved NOTHING —"
    echo "      the fixtures never reach code that calls an overridden routine."
    exit 1
fi
echo "PASS: ${total_compared} call(s) compared against the ROM, 0 disagreed."
