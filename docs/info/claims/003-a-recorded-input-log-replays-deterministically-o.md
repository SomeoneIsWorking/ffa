---
id: C003
kind: claim
status: holds
created: 2026-08-06
tags: testing,determinism
depends: src/app/input_log.cpp, src/app/window.cpp
---

## Claim

A recorded input log replays deterministically on the guest machine, so a play session is a reusable regression fixture.

## Evidence

The same log replayed headlessly twice produced byte-identical screenshots (sha1 a163c67e...) and identical state (mainState $11). Log rejects empty, unparsable and out-of-order files rather than replaying as 'no buttons pressed'.

## What would falsify it

two replays of one log diverging in screenshot hash or state — which would mean the core, the log, or the input timing has become nondeterministic
