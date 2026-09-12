#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${REPO_DIR}"

if (( $# != 0 )); then
    printf '%s\n' 'run.sh accepts no arguments; configure the ROM through .env, FFA_ROM, or the first-launch picker.' >&2
    exit 2
fi

exec uv run --frozen python bootstrap.py
