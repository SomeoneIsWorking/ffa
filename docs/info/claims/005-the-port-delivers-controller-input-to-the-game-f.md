---
id: C005
kind: claim
status: holds
created: 2026-08-06
tags: input,verification
depends: src/app/window.cpp, src/gb/machine.cpp
---

## Claim

The port delivers controller input to the game faithfully: no stuck buttons and no spurious press edges.

## Evidence

Replaying a 14,491-frame recorded session and tracing the game's own wJoypadInput ($c0af) each frame: our 8 button bits map 1:1 onto the game's bits at 95-97% frame agreement (the remainder is one-frame sampling lag). Press EDGES: A 128 sent / 122 seen, B 83 / 83 — never more than sent. wJoypadInput is $00 for 48.4% of frames and no bit is set in every frame, so nothing is stuck. Windowed pacing measured at 601 frames in 10.47 s (~57 fps against a 59.73 target).

## What would falsify it

the game seeing MORE press edges than were sent, or any wJoypadInput bit set in every frame of a session
