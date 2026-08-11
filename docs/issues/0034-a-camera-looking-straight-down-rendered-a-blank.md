---
id: 34
title: A camera looking straight down rendered a blank frame
status: resolved
symptom: --camera 90,60,10 draws nothing: the whole diorama frame is the clear colour, geometry and sprites both, while the same scene renders correctly at pitch 52
tags: render,camera,nan,instrument
created: 2026-08-11
updated: 2026-08-11
---

**Symptom:** `--camera 90,...` — the documented way to compare the diorama with the game's own
top-down picture — produced an empty frame. Nothing in the log said so: the mesh reported its
vertices, the sprite builder reported its quads, the render reported its pixel count. Only the
picture was missing.

**Cause:** `mat_look_at` built the camera's right vector as `forward x (0,1,0)`. Looking straight
down, forward IS (0,-1,0), so that cross product is the zero vector; normalising it divided by
zero, and NaN propagated through the whole view matrix. Every vertex then clipped away. The
billboard right vector was computed the same way and went NaN with it, so the characters vanished
too.

**Fix:** the right vector now comes from the YAW ALONE — `(cos yaw, 0, -sin yaw)` — and up is
`right x forward`. Yaw-derived, there is no degenerate direction at all: pitch 90 is an ordinary
pose. It is also the correct vector for billboarding on its own terms, because an upright character
turns about the world's y axis only. `camera_basis()` in `src/render/diorama.cpp` is now the single
place both come from, and it is exposed in the header so it can be checked without a GPU.

**Why it survived so long:** an all-NaN frame and a camera pointed at nothing look identical, and
the failing pose was one nobody rendered — it lived in the `--help` text as advice. The regression
test asserts the basis is finite at pitch 90 AND that north is up on screen there; reverting the
fix makes it fail (verified by mutation, `tests/render_tests.cpp`).
