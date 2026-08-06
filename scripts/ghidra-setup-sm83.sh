#!/usr/bin/env bash
# Install the SM83 (Game Boy CPU) language into Ghidra.
#
# Ghidra ships Z80 but NOT SM83. They are different CPUs — SM83 has no IX/IY and reuses those
# opcodes for LDH, LD (HL+), LD (HL-), so disassembling SM83 as Z80 produces plausible, wrong code.
#
# Only the SLEIGH language is installed (no Gradle build needed); GhidraBoy's loader/analyzer are
# not required because this project imports bank 0 as a raw binary at $0000.
set -euo pipefail

command -v analyzeHeadless >/dev/null || { echo "analyzeHeadless not on PATH" >&2; exit 1; }
GHIDRA_ROOT="$(dirname "$(dirname "$(readlink -f "$(command -v analyzeHeadless)")")")"
VER="$(basename "${GHIDRA_ROOT}")"
EXT="${HOME}/.config/ghidra/${VER}/Extensions/GhidraBoySM83"
SRC="$(mktemp -d)"

trap 'rm -rf "${SRC}"' EXIT
git clone --depth 1 https://github.com/Gekkio/GhidraBoy.git "${SRC}/ghidraboy" >/dev/null 2>&1

mkdir -p "${EXT}/data/languages"
cp "${SRC}"/ghidraboy/data/languages/* "${EXT}/data/languages/"
cp "${SRC}"/ghidraboy/data/sleighArgs.txt "${EXT}/data/" 2>/dev/null || true
cp "${SRC}"/ghidraboy/LICENSE "${EXT}/" 2>/dev/null || true
printf 'MODULE FILE LICENSE: LICENSE Apache-2.0\n' > "${EXT}/Module.manifest"

"${GHIDRA_ROOT}/support/sleigh" -a "${EXT}/data/languages" 2>&1 | grep -E 'successfully compiled|ERROR'
[[ -f "${EXT}/data/languages/sm83.sla" ]] || { echo "sm83.sla was not produced" >&2; exit 1; }
echo "SM83 language installed at ${EXT}"
