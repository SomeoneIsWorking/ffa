---
id: 36
title: RLE door path disagrees with the game on 17 moves — cause still unknown
status: open
symptom: Implementing the RLE door path made check-collision.sh fail with 17 disagreements, all on map $01
tags: dead-end
created: 2026-08-11
updated: 2026-08-11
---

An implementation of the RLE door branch FAILED the collision gate, and the failure is more useful than the attempt.

WHAT WAS TRIED: getDoorStatus (00:23b9) returns immediately with B=0 and Z set when wMapEncodingType is 0. wMapEncodingType is loaded at 00:2724 from the first byte at wMapTablePointer, which is exactly the field tools/extract/ffa_rom.py reports as `encoding`, and that says maps $00 $01 $07 $0e $0f are encoding 0. So the door branch on those maps should reduce to the object's direction byte plus attribute bit $08, with no door table needed. Implemented, wired into scripts/check-collision.sh.

WHAT HAPPENED: 17 disagreements, exactly the 17 observed door passes on map $01. Reverted.

THE DEAD END, stated so nobody repeats it: A STATIC READ OF THE MAP TABLE DOES NOT PREDICT THE RUNTIME BRANCH. The byte is loaded from there, but nothing establishes that the value still matches at the moment collision runs, and the behaviour says it does not. Read $c3f8 through the symbol table before writing any branch conditioned on encoding type.

WHAT IT RULED IN: if getDoorStatus returns NZ ("not a door location") then .jr_00_1991 does not jump to $19d8 at all — it falls through to $199c, which calls getRoomMetaTileAttributes for the SINGLE LEFT METATILE and runs call_00_1a0b on that one tile. That passes a cell whose ANDed pair is $00 whenever only one of the two metatiles is blocking, which accounts for every observed pass without invoking a door table. Read $199c next.

REUSABLE FAILING CASES, from tests/fixtures/enemies.log: map $01 room (3,6) moving south at D=0..7 E=14 with attr=$0400; map $01 room (2,7) at D=8..17 E=10/11 with attr=$0500. Any candidate rule must pass these before it is believed.

NOT DISPROVEN: the transcription of the $19f1 / $19bc branch itself. Only the claim that those maps reach it.

### Note (2026-08-11)
CORRECTION — THIS ISSUE'S OWN DIAGNOSIS IS WRONG, MEASURED 2026-08-11.

wMapEncodingType is now bound in the state view and read LIVE at the moment the collision runs. For all 17 failing moves on map $01 it reads 0, and for all 9 on map $04 it reads 1 — exactly what the static map table said. So the static byte DOES predict the runtime value, the premise it was accused of breaking is fine, and "read $c3f8 before trusting the encoding" is advice aimed at a problem that does not exist.

The 17 disagreements are real; the explanation was not. What is actually wrong is the transcription of the $19d8 / $19f1 branch, or the coordinates handed to it — not the branch-selection premise.

WHAT IS NOW PINNED DOWN, so the next attempt starts further along:
- Map $01 is encoding 0, so getDoorStatus (00:23b9) returns at `ret Z` with B=0 and C untouched, both times. Control therefore does reach $19d8 and then $19f1. The alternative path at $199c is NOT taken on these moves, so that read is a lower priority than it looked.
- C is the direction byte (claim C027, dispatcher at 00:06fc). For a southward move bits 0 and 1 are clear, so $19f1 falls past both `bit n,C` tests to `bit 0,E`.
- Tracing that gives BLOCKED for every one of the 17: e.g. map $01 room (3,6) south, D=0, E=14, so E is 15 at $19f9 and odd. The game passed. One of the steps in that chain is wrong and reading harder has not found which.

WHY READING IS NOT ENOUGH ANY MORE: every static path traced so far terminates in "blocked", so the error is in a value, not in the control flow — the E that reaches $19f9, or the attr feeding the $30 test, or the mode. The decisive instrument is to observe the guest at $19f1 directly. The machinery exists: GB_set_execution_callback is already wired for native overrides (src/gb/machine.cpp), so a read-only hook at $19f1 that logs C, D, E and HL would settle it in one replay. That is the next step, not more listing.

METHOD LESSON, and it is the same one as issue #29 one level up: when a trace and an observation disagree, the confident part of the trace is the suspect. Here the confident part was "encoding 0 means the early return", which was RIGHT, and blaming it produced a plausible, well-evidenced, wrong root cause that was committed. A failing gate localises a defect; it does not name it.
