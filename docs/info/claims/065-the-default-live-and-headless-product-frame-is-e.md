---
id: C065
kind: claim
status: holds
created: 2026-08-21
tags: render,window
depends: src/app/window.cpp#default_window_extent, tests/app_tests.cpp#test_default_window_extent
reconfirmed: 2026-08-21
verified_at: 2026-08-21 13:33:06
---

## Claim

The default live and headless product frame is exact 16:9: scale 4 produces 1024x576, while the 160x144 reference view remains integer-scaled and letterboxed.

## Evidence

tests/app_tests.cpp exercises scale 4 and the clamped minimum; a real headless render at scratch/screenshots/widescreen.png was identified as 1024x576 and visually retained undistorted Game Boy pixels.

## What would falsify it

A default live or headless launch produces a non-16:9 frame, or the 2D reference is stretched instead of integer-scaled.

## Re-confirmed 2026-08-21

The full project verifier passed 16/16 CTest plus selftest, clang-format, clang-tidy, and structure on 2026-08-21; ./run.sh --frames 2 --no-vsync exercised the default live launcher successfully.

## Re-confirmed 2026-08-21

Full verify passed after connected-world integration and the default launcher opened successfully at the shared Window extent; the 1024x576 real headless render remains the sizing evidence.
