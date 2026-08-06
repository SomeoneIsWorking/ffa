---
id: C012
kind: claim
status: holds
created: 2026-08-06
tags: dx,colour
depends: src/core/ips.cpp, src/gb/machine.cpp
---

## Claim

The DX colour image runs correctly and its per-scene CGB palettes are harvestable.

## Evidence

With IPS expansion padded $00 (sha1 1ef57a4e), the DX title renders exactly and gameplay renders in full colour: 15 distinct on-screen colours, 61/64 palette entries programmed. Confirmed independently by SameBoy's own headless tester, which showed the same garbage as our binary before the fix and a correct picture after. The state view still binds on the DX image and cross-checks 2/2 against OAM.

## What would falsify it

the DX picture regressing, or its sha1 changing away from 1ef57a4e (which would mean the applier changed again)
