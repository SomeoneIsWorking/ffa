---
id: 57
title: --goto-script ran the script AND then synthetically re-called the loader, blanking some rooms and contaminating every palette capture
status: resolved
symptom: Some rooms screenshot as uniform black after a --goto-script warp despite LCDC $e7, scroll 0 and a grid matching 80/80 — map $00 (1,0) and (10,9) did. Every palette dump taken this session went through the same doubled path.
tags: harness,palette,instrument,re
created: 2026-08-12
updated: 2026-08-12
---

## The bug, in my own code

`--goto-script` was a MODIFIER on `--goto`, not an alternative to it. The script block handed the
ROM a script, waited for the engine to finish the six-step load, reported success — and then
execution fell straight through into the synthetic `call_guest(drawRoomFromMap)` that plain
`--goto` uses. A second, redundant room load, entered from wherever the machine happened to be.

    map $00 (1,0)   16 distinct colours on screen after the script
                     3 distinct colours after the synthetic call

Fixed by making the synthetic call conditional on `!opts.goto_script`. Both previously-blank rooms
now display (15 and 18 colours), and the rooms that already worked still do.

## How it hid, and this is the part worth remembering

The codemap said **"--goto-script is the complete one: it ... lets the ENGINE dispatch all six
steps"**, which reads as though it REPLACES the subroutine path. I wrote that sentence earlier in
the same session, then believed it instead of reading the code underneath it. A doc describing
intent rather than behaviour is worse than no doc, because it is consulted with confidence.

I escalated this to a seven-agent workflow before reading ~15 lines of my own code. The answer was
in the file the whole time.

## WHAT IT CONTAMINATED — the expensive part

Every palette dump this session was captured through the doubled path, so all of them record what
the machine looked like AFTER a redundant synthetic load. Re-captured through the fixed path:

    map $00 (5,5)   derivation 26   game programmes 26    MATCH
    map $0e (1,5)   derivation 29   game programmes 29    MATCH
    map $08 (1,4)   derivation 32   game programmes 32    MATCH
    map $08 (4,4)   derivation 32   game programmes 32    MATCH
    map $09 (4,2)   derivation 31   game programmes 234   DIFFERS

**The two-table finding SURVIVES** — bias $61 is confirmed on three maps through a clean path, and
that is C058's core. **The 0-means-block-$1f SENTINEL RULE DOES NOT.** The one sentinel room
re-tested programmes block 234, the same effects-region block the $7f rooms and map $0f (3,0)
produce. The rule was measured entirely on contaminated captures.

The gate's DX fixtures were cut from three to one for the same reason — see #56.

## Also surfaced

A clean script load leaves the STATUS WINDOW on screen over the bottom rows, which the ROM render
does not draw (72 cells on map $00 (5,5)). `check_extraction` needs to exclude rows at/below WY
when the window is enabled before those rooms can be fixtures.
