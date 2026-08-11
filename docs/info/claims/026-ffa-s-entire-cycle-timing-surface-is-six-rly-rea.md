---
id: C026
kind: claim
status: holds
created: 2026-08-11
tags: timing,hooks,overrides,cycles,rLY,overrides-transparency
depends: third_party/FFA-Disassembly
---

## Claim

FFA's entire cycle-timing surface is six rLY reads, six rSTAT mode-polling loops and a vblank tick counter — and there is no timer at all

## Evidence

Enumerated over the reassembled disassembly (16 banks, 59,531 lines). rLY ($ff44) is read at SIX sites: five direct (00:1de6 and 00:2168/00:216e and 00:2d7a/00:2d83) and ONE INDIRECT at 00:1e0e, 'ldh A,[C]' with C loaded $44 at 00:1e0c. rSTAT ($ff41) is polled at SIX further indirect sites (00:0360, 00:0365, 00:1d67, 00:1d6c, 00:1d7c, 00:1d81), all 'ldh A,[C]' with C=$41, all spin loops of the form 'and A,$03 / jr' that wait for PPU mode 0 before writing VRAM. rLYC is written at 00:0315 and 00:034f, rSTAT at 00:02ed. THERE IS NO READ OR WRITE OF rDIV, rTIMA, rTMA OR rTAC IN ANY BANK, and isrTimer (00:0050) is 'call DummyInterruptHandler / reti'. DisableLCD (00:2168) is called from exactly one place, InitPreIntEnable at 00:1ff4, i.e. at boot — the LCD is never off during gameplay. Add the MainLoop catch-up loop (00:1fe7 'dec [wVBlankDone] / jr NZ .skipVBlankWait', ISR inc at 00:0081), which decides the NUMBER of logic ticks run per frame. Those are all the channels by which cycle count can reach game state. NOTE THE TWO KINDS: the rLY deadlines are one-shot budget checks that TRUNCATE work when the beam has passed a line, so saving cycles changes how much gets done; the rSTAT mode loops are busy-waits that consume whatever is needed and therefore ABSORB timing differences rather than transmitting them. Only the first kind is a leak.

## What would falsify it

Falsified if any read of a timing-relevant I/O register exists that this enumeration misses. THE METHOD MATTERS AND IS THE LIKELIEST FAILURE: a grep for the SYMBOL 'rLY' finds five sites and misses 00:1e0e entirely, because that one reaches $ff44 through 'ldh A,[C]'. Any re-check must enumerate the indirect forms ('ldh A,[C]', 'ldh [C],A') and trace each C, not just grep register names — the six rSTAT loops are invisible to the naive method too. Also falsified if a bank not covered by the disassembly is found, if the submodule pin moves and the addresses shift (re-run scripts/build-rom.sh), or if DisableLCD acquires a second caller, which would mean the LCD can be off during gameplay and the rLY deadlines can be dodged.
