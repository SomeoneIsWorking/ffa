---
id: 46
title: Widening the collision oracle past the player invented 98 disagreements and two verified modes, all fake
status: resolved
symptom: Removing the player filter from the exact collision oracle reported mode 1 at 2212/2310 with 98 DISAGREED, plus modes 2 and 3 newly verified at 8/8 and 10/10. All of it was the instrument.
tags: collision,probe,instruments,gotcha
created: 2026-08-12
updated: 2026-08-12
---

## What I was doing

Frontier step `metatile-collision` says movement modes 0/2/4/6/7 are transcribed against no
evidence. The probe's exact oracle — which reads the guest's own A/HL/D/E at the call and the Z
flag the caller branched on — was filtered to the PLAYER. That filter is a leftover from the older
delta-based model, which needed the player's position; the exact oracle needs no position at all.
So the filter was throwing away every other object's call, including 152 mode-0 calls per run.

## The trap

Widening it produced, immediately and plausibly:

* mode 1: 2212/2310 agreed, **98 DISAGREED**
* mode 2: 8/8 agreed — a mode with no prior evidence, now 'verified'
* mode 3: 10/10 agreed — likewise

Two new modes verified and a real-looking rule defect. Every part of it false.

## Cause

`checkTileCollision` and the four verdict sites ($0720/$0755/$078d/$07c4) are separate hooks, and
the pairing is 'the next verdict after this call'. For the player alone that held. Across objects
it does not: an object's call can be followed by a DIFFERENT object's verdict, and the probe then
scores one object's inputs against another's answer.

The tell was there to read and I nearly didn't: the 98 disagreements were all one-directional
('the game said passable, the rule says BLOCKED'), and the player's own 1696 calls agreed 100%. A
real rule defect does not politely spare the player.

## Fix

Record `wObjectIDCopy` at the call, re-read it at the verdict, and score only when they match.
Mismatches are counted and REPORTED as pairing failures — scored as neither agreement nor
disagreement, because a dropped capture is not evidence either way.

    mode 1: 2160/2160 verified of 2537 seen
    168 capture(s) DROPPED because the verdict belonged to a different object

The 98 disagreements were mispairings. So were modes 2 and 3 entirely.

## What is actually gained

Real, and smaller than the fake version: the rule is now verified on **2160 mode-1 calls across all
objects**, up from 1696 player-only. Nothing else changed, and the player-only figures existing
claims cite are untouched by construction.

## What this exposed about the unnamed modes

They cannot be verified this way at all, and the report now says so instead of saying 'not reached':

    mode 0: 152 call(s) seen but 0 VERIFIED (no verdict of its own)

Mode-0 objects call `checkTileCollision` but their answer never returns through the four verdict
sites — those are the player-style movement dispatch. So 'mode 0 is exercised 152 times' is
evidence the mode EXISTS, not evidence the rule is right about it. Verifying it needs finding where
mode-0 callers consume the result, which is unread RE.

## The transferable lesson

When widening an oracle's population, the pairing assumption that held for the narrow population is
the first thing to re-check — before believing anything the wider run reports, especially when it
reports something you were hoping to find.
