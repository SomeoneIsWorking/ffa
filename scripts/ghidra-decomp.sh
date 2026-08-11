#!/usr/bin/env bash
# Decompile SM83 functions to C, with the disassembly's symbol names applied.
#
#   ./scripts/ghidra-decomp.sh 255d 2546 23b9          # bank 0 of the base ROM
#   FFA_BANK=12 FFA_IMAGE=dx ./scripts/ghidra-decomp.sh 4095 40be
#
# FFA_BANK selects the bank (hex, default 0) and FFA_IMAGE picks `base` (default) or `dx`. Each
# (image, bank) pair gets its OWN Ghidra program, because a bank is imported at the address it is
# mapped at — $0000 for bank 0, $4000 for every other — and decompiling bank 5's code against
# bank 0's bytes produces confident nonsense rather than an error.
#
# THE DX IMAGE IS WHY THIS IS PARAMETERISED. The disassembly covers the base ROM only, so any code
# the colour patch ADDS — banks $10 and up — has no listing at all and Ghidra is the only reading
# of it there is. Symbols are still applied for bank 0 targets; a DX bank has none, and the output
# says so rather than implying the names are known.
#
# Output lands in scratch/decomp/<image>-<bank>-<addr>_<name>.c — NOT build/, which `rm -rf build`
# destroys and which is for build products. Re-importing into a fresh Ghidra project is slow.
#
# Ghidra ships no SM83 processor (only Z80, which is a DIFFERENT CPU — it has IX/IY where SM83 has
# LDH and LD (HL+), so a Z80 decode would be silently wrong). The language module comes from
# GhidraBoy's SLEIGH spec; scripts/ghidra-setup-sm83.sh installs it.
set -euo pipefail

readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly PROJ="${REPO_DIR}/scratch/ghidra"
readonly ROM_SYM="${REPO_DIR}/third_party/FFA-Disassembly/rom.sym"

die() { echo "error: $*" >&2; exit 1; }
[[ $# -gt 0 ]] || die "usage: [FFA_BANK=<hex>] [FFA_IMAGE=base|dx] $0 <hex-addr> [hex-addr ...]"
command -v analyzeHeadless >/dev/null || die "analyzeHeadless not on PATH"
[[ -f "${ROM_SYM}" ]] || die "no rom.sym — run ./scripts/build-rom.sh first"

BANK_HEX="${FFA_BANK:-0}"
BANK=$((16#${BANK_HEX}))
IMAGE="${FFA_IMAGE:-base}"
[[ "${IMAGE}" == base || "${IMAGE}" == dx ]] || die "FFA_IMAGE must be 'base' or 'dx', not '${IMAGE}'"

# Bank 0 lives at $0000; every other bank is mapped into the $4000 window, and importing it at
# $0000 would put every internal jump 0x4000 out.
if (( BANK == 0 )); then BASE_ADDR=0x0000; else BASE_ADDR=0x4000; fi

PROG="$(printf '%s-bank%02x.bin' "${IMAGE}" "${BANK}")"
RAW="${REPO_DIR}/scratch/raw/${PROG}"

mkdir -p "${PROJ}" "${REPO_DIR}/scratch/raw" "${REPO_DIR}/scratch/decomp"

if [[ ! -f "${RAW}" ]]; then
    if [[ "${IMAGE}" == dx ]]; then
        # The patched image is built by the port, never stored: it is game content.
        IMG="${REPO_DIR}/scratch/raw/dx-image.gb"
        [[ -f "${IMG}" ]] || die "no patched image at ${IMG} — make one with:
    ./build/ffa --dx --headless --frames 1 --dump-image ${IMG}
  (or copy your own patched build there; it is gitignored)"
    else
        IMG="${FFA_ROM:-}"
        if [[ -z "${IMG}" && -f "${REPO_DIR}/.env" ]]; then
            IMG="$(sed -n 's/^[[:space:]]*FFA_ROM[[:space:]]*=[[:space:]]*//p' "${REPO_DIR}/.env" | tail -1 | tr -d '"'"'"'')"
        fi
        [[ -n "${IMG}" && -f "${IMG}" ]] || die "no ROM found (FFA_ROM or .env) — cannot import"
    fi
    size=$(stat -c%s "${IMG}")
    (( BANK * 16384 < size )) || \
        die "${IMAGE} image is ${size} bytes, i.e. $((size / 16384)) bank(s) — there is no bank \$${BANK_HEX}. EXTRACTED NOTHING."
    dd if="${IMG}" of="${RAW}" bs=16384 skip="${BANK}" count=1 status=none
fi

if ! analyzeHeadless "${PROJ}" ffa -process "${PROG}" -noanalysis -scriptPath /dev/null \
        >/dev/null 2>&1; then
    echo "importing ${IMAGE} bank \$${BANK_HEX} as SM83 at $(printf '$%04x' ${BASE_ADDR})..."
    analyzeHeadless "${PROJ}" ffa -import "${RAW}" \
        -processor "SM83:LE:16:default" -loader BinaryLoader -loader-baseAddr "${BASE_ADDR}" \
        >/dev/null 2>&1
    if (( BANK == 0 )) && [[ "${IMAGE}" == base ]]; then
        FFA_SYM="${ROM_SYM}" FFA_BANK=0 analyzeHeadless "${PROJ}" ffa -process "${PROG}" \
            -noanalysis -scriptPath "${REPO_DIR}/tools/ghidra_scripts" \
            -postScript FfaApplySymbols.py 2>&1 | grep -E 'FfaApplySymbols|created block' || true
    else
        echo "note: no symbols applied — rom.sym covers the BASE image's bank 0 only, so every"
        echo "      name in this output is Ghidra's guess, not the disassembly's."
    fi
fi

targets="$(IFS=,; echo "$*")"
FFA_DECOMP="${targets}" FFA_OUT="${REPO_DIR}/scratch/decomp" \
FFA_PREFIX="${IMAGE}-$(printf '%02x' ${BANK})-" \
analyzeHeadless "${PROJ}" ffa -process "${PROG}" -noanalysis \
    -scriptPath "${REPO_DIR}/tools/ghidra_scripts" -postScript FfaDecomp.py \
    2>&1 | grep -E '^FfaDecomp:' || die "decompile produced no output"
