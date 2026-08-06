#!/usr/bin/env bash
# Rebuild the ROM from the disassembly submodule and prove it is byte-identical to the player's copy.
#
# This is the project's foundation gate. Everything downstream — every extracted table, every symbol
# address, every hook — assumes the disassembly describes exactly the ROM being run. If this script
# fails, nothing built on top of it can be trusted, so it fails loudly rather than warning.
#
# Side effect (the reason to run it): third_party/FFA-Disassembly/rom.sym, the 10k-symbol table used
# by the extraction pipeline and the native override hooks.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly DISASM_DIR="${REPO_DIR}/third_party/FFA-Disassembly"
readonly SCRATCH="${REPO_DIR}/scratch"
readonly RGBDS_PREFIX="${FFA_RGBDS_PREFIX:-${SCRATCH}}"

die() { echo "error: $*" >&2; exit 1; }

[[ -f "${DISASM_DIR}/Makefile" ]] || die "submodule missing — run: git submodule update --init"

# --- toolchain ------------------------------------------------------------------------------------
# rgbds 0.9.0 is what this disassembly has been verified to assemble with. A distro rgbds is used if
# present; otherwise it is built from source into scratch/ (no root required).
if command -v rgbasm >/dev/null 2>&1; then
    RGBDS_BIN="$(dirname "$(command -v rgbasm)")"
elif [[ -x "${RGBDS_PREFIX}/bin/rgbasm" ]]; then
    RGBDS_BIN="${RGBDS_PREFIX}/bin"
else
    echo "rgbds not found — building v0.9.0 into ${RGBDS_PREFIX}"
    mkdir -p "${SCRATCH}/raw" "${SCRATCH}/logs"
    [[ -d "${SCRATCH}/raw/rgbds" ]] || \
        git clone --depth 1 --branch v0.9.0 https://github.com/gbdev/rgbds.git "${SCRATCH}/raw/rgbds"
    make -C "${SCRATCH}/raw/rgbds" -j"$(nproc)" PREFIX="${RGBDS_PREFIX}" \
        > "${SCRATCH}/logs/rgbds-build.log" 2>&1 || die "rgbds build failed — see scratch/logs/rgbds-build.log"
    make -C "${SCRATCH}/raw/rgbds" install PREFIX="${RGBDS_PREFIX}" \
        >> "${SCRATCH}/logs/rgbds-build.log" 2>&1 || die "rgbds install failed"
    RGBDS_BIN="${RGBDS_PREFIX}/bin"
fi
export PATH="${RGBDS_BIN}:${PATH}"
echo "rgbds: $(rgbasm --version) from ${RGBDS_BIN}"

# --- build ----------------------------------------------------------------------------------------
mkdir -p "${SCRATCH}/logs"
make -C "${DISASM_DIR}" -j"$(nproc)" > "${SCRATCH}/logs/disasm-build.log" 2>&1 \
    || die "assembly failed — see scratch/logs/disasm-build.log"

# --- gate 1: the disassembly reproduces its own recorded hash ---------------------------------------
( cd "${DISASM_DIR}" && md5sum -c rom.gb.md5 ) || die "rebuilt ROM does not match the disassembly's own md5"

# --- gate 2: it is byte-identical to the player's ROM -----------------------------------------------
# Optional only in the sense that a contributor may not have the ROM to hand; when it IS available
# this is the check that matters, because gate 1 alone only proves self-consistency.
PLAYER_ROM="${FFA_ROM:-}"
if [[ -z "${PLAYER_ROM}" && -f "${REPO_DIR}/.env" ]]; then
    PLAYER_ROM="$(sed -n 's/^[[:space:]]*FFA_ROM[[:space:]]*=[[:space:]]*//p' "${REPO_DIR}/.env" | tail -1 | tr -d '"'"'"'')"
fi
for candidate in "${REPO_DIR}/rom.gb" "${REPO_DIR}/ffa.gb"; do
    [[ -n "${PLAYER_ROM}" ]] && break
    [[ -f "${candidate}" ]] && PLAYER_ROM="${candidate}"
done

if [[ -n "${PLAYER_ROM}" && -f "${PLAYER_ROM}" ]]; then
    if cmp -s "${DISASM_DIR}/rom.gb" "${PLAYER_ROM}"; then
        echo "byte-identical to ${PLAYER_ROM}"
    else
        die "rebuilt ROM differs from ${PLAYER_ROM} — the disassembly does not describe this ROM"
    fi
else
    # NOT a pass. Say exactly what was not checked, so a clean run is never mistaken for a full one.
    echo "WARNING: gate 2 SKIPPED — no player ROM found (checked FFA_ROM, .env, rom.gb, ffa.gb)."
    echo "         Self-consistency was proven; equality with the ROM you will actually run was NOT."
fi

echo "symbols: $(grep -c '^[0-9A-F]' "${DISASM_DIR}/rom.sym") in ${DISASM_DIR}/rom.sym"
echo "OK"
