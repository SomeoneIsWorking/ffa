#!/usr/bin/env bash
# Decompile bank-0 SM83 functions to C, with the disassembly's symbol names applied.
#
#   ./scripts/ghidra-decomp.sh 255d 2546 23b9
#
# Output lands in scratch/decomp/<addr>_<name>.c — NOT build/, which `rm -rf build` destroys and
# which is for build products. Re-importing a 256 KiB ROM into a fresh Ghidra project is slow.
#
# Ghidra ships no SM83 processor (only Z80, which is a DIFFERENT CPU — it has IX/IY where SM83 has
# LDH and LD (HL+), so a Z80 decode would be silently wrong). The language module comes from
# GhidraBoy's SLEIGH spec; scripts/ghidra-setup-sm83.sh installs it.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly PROJ="${REPO_DIR}/scratch/ghidra"
readonly ROM_SYM="${REPO_DIR}/third_party/FFA-Disassembly/rom.sym"

die() { echo "error: $*" >&2; exit 1; }
[[ $# -gt 0 ]] || die "usage: $0 <hex-addr> [hex-addr ...]  (bank 0 only)"
command -v analyzeHeadless >/dev/null || die "analyzeHeadless not on PATH"
[[ -f "${ROM_SYM}" ]] || die "no rom.sym — run ./scripts/build-rom.sh first"

# One-time: import bank 0 and apply symbols.
if [[ ! -d "${PROJ}/ffa.rep" ]]; then
    ROM="${FFA_ROM:-}"
    if [[ -z "${ROM}" && -f "${REPO_DIR}/.env" ]]; then
        ROM="$(sed -n 's/^[[:space:]]*FFA_ROM[[:space:]]*=[[:space:]]*//p' "${REPO_DIR}/.env" | tail -1 | tr -d '"'"'"'')"
    fi
    [[ -n "${ROM}" && -f "${ROM}" ]] || die "no ROM found (FFA_ROM or .env) — cannot import"

    mkdir -p "${PROJ}" "${REPO_DIR}/scratch/raw" "${REPO_DIR}/scratch/decomp"
    head -c 16384 "${ROM}" > "${REPO_DIR}/scratch/raw/bank00.bin"
    echo "importing bank 0 as SM83..."
    analyzeHeadless "${PROJ}" ffa -import "${REPO_DIR}/scratch/raw/bank00.bin" \
        -processor "SM83:LE:16:default" -loader BinaryLoader -loader-baseAddr 0x0000 \
        >/dev/null 2>&1
    FFA_SYM="${ROM_SYM}" FFA_BANK=0 analyzeHeadless "${PROJ}" ffa -process bank00.bin -noanalysis \
        -scriptPath "${REPO_DIR}/tools/ghidra_scripts" -postScript FfaApplySymbols.py \
        2>&1 | grep -E 'FfaApplySymbols|created block' || true
fi

targets="$(IFS=,; echo "$*")"
FFA_DECOMP="${targets}" FFA_OUT="${REPO_DIR}/scratch/decomp" \
analyzeHeadless "${PROJ}" ffa -process bank00.bin -noanalysis \
    -scriptPath "${REPO_DIR}/tools/ghidra_scripts" -postScript FfaDecomp.py \
    2>&1 | grep -E '^FfaDecomp:' || die "decompile produced no output"
