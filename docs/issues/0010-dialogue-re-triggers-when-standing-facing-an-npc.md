---
id: 10
title: Dialogue re-triggers when standing facing an NPC — 'like a button was stuck'
status: resolved
symptom: Holding or tapping toward an NPC repeatedly re-opens dialogue; text blows through on its own
tags: input,gameplay,not-a-port-bug
created: 2026-08-06
updated: 2026-08-06
---

**Not a port bug. The input path was measured and is faithful** — see claim about input delivery. No stuck bit, no spurious edges, correct pacing.

**Actual cause, from the ROM:** `updateJoypadInput` (bank02:4239) computes newly-pressed into B *but leaves the CURRENT HELD state in C*, and several callers use C, not B. For example bank00:3506 does `ld A, C / or A, A / ret NZ` — 'proceed as soon as ANY button is held'. So the dialogue-advance path is level-triggered, not edge-triggered: any button held for a dozen frames advances text repeatedly and can immediately re-open a talk.

**Why it feels worse here than on hardware:** a keyboard tap is longer than a d-pad tap. Measured over a real session, A was held **12.2 frames (~200 ms) on average** across 378 presses. On the original hardware the same code behaves the same way — it is just harder to hold a Game Boy button that long.

**If we want to fix it,** that belongs in native overrides (the port is explicitly allowed to improve on the original), NOT in the input layer — clamping hold length there would desynchronise recorded input logs and lie about what the player did.
