---
id: 36
title: Static map-encoding byte does not predict the runtime door branch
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
