"""``python -m packaging_ci`` runs the packaging CLI."""

from __future__ import annotations

from packaging_ci.cli import main

if __name__ == "__main__":
    raise SystemExit(main())