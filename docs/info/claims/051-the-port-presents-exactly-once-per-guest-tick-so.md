---
id: C051
kind: claim
status: falsified
created: 2026-08-12
tags: render,interpolation,loop
depends: src/app/window.cpp#Window::run
reconfirmed: 2026-08-20
verified_at: 2026-08-20 23:05:37
falsified_on: 2026-08-22
---

## Claim

The port presents exactly once per guest tick, so there are no intermediate frames for entity interpolation to fill — decoupling presentation from the sim tick is a PREREQUISITE of the entity-interpolation step, not part of it

## Evidence

Static read of the whole interactive loop, src/app/window.cpp:177-257. It contains exactly ONE machine.run_frame() (line 242) and exactly ONE present() (line 246), in the same iteration and the same scope, and grep over all of src/ finds no other call site of either in a presenting path (main.cpp:1488 is the headless path, which never presents). While unpaused the ratio is therefore exactly 1:1; while paused, present continues and the guest does not, so present >= tick always and equality holds during play. The loop paces itself to kFrameSeconds = 1/59.7275 (window.cpp:16) REGARDLESS of the display's refresh rate, so on a 144 Hz panel it presents 59.7 times a second and leaves 84 refreshes unused. Consequence: a dusklight-style prev<->cur lerp added today would evaluate at step=1.0 on every frame and be a measurable no-op. DENOMINATOR AND BLIND SPOTS: this is a static read of a 30-line loop where the relationship is syntactically evident, NOT a runtime measurement — I did not instrument a present counter, because every windowed path needs a display and GPU work is not something to launch casually here. I also have NOT measured the visual artifact the step exists to fix: at 1 guest pixel = 1/16 world unit per tick, the steppiness may be minor and the real prize may be high-refresh presentation rather than smoothness at 60 Hz. Someone should measure that before spending the loop rewrite.

## What would falsify it

a present counter and a guest-tick counter incremented in Window::run that disagree during unpaused play, or any second presenting call site appearing in src/ — either would mean the loop is no longer 1:1 and the prerequisite has already been met

## Re-confirmed 2026-08-20

2026-08-20: current Window::run still has one machine.run_frame call at line 249 and one present call at line 253 in the same loop; the other run_frame sites are headless main paths and no other Window present call exists. Full verifier and four-frame launcher smoke pass.

## FALSIFIED 2026-08-22

Commit 3ed7823 introduced explicit gameplay cadence. Vanilla remains one guest tick per presented step, but enhanced mode consumes 38-44 guest ticks while the ROM is in room-scroll states and presents only the settled destination; the former project-wide 1:1 statement is therefore false.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
