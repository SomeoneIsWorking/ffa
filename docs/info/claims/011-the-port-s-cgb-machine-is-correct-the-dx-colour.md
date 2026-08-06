---
id: C011
kind: claim
status: falsified
created: 2026-08-06
tags: dx,cgb
depends: src/gb/machine.cpp
falsified_on: 2026-08-06
---

## Claim

The port's CGB machine is correct; the DX colour image runs its game logic but renders garbled.

## Evidence

Base ROM forced to CGB-E renders the title screen perfectly and in colour (DMG-compat palettes) — so the CGB path, boot ROM and framebuffer are sound. The DX image on the same machine boots, reports map $07 room (1,1) (the title, matching the DMG run) with an identical parked entity table, and programs 55/64 CGB palette entries — yet its picture is garbled and byte-identical across frames 300/1200/5000. Logic runs, rendering does not. The patched image itself is sound: header checksum $f7 computed = stored (the one the boot ROM enforces); the global checksum mismatch is normal for a hack.

## What would falsify it

the DX picture becoming correct without a code change (would mean it was a transient), or the base ROM also rendering wrong on CGB (would move the fault into our machine)

## FALSIFIED 2026-08-06

Superseded: the DX image renders correctly. The fault was mine — src/core/ips.cpp padded the expanded region with $ff instead of $00, so 768 KiB of the grown ROM was wrong. With $00 padding the title and gameplay render in full colour. The claim's statement that 'our CGB machine is correct' still holds and is now covered by the dx-palettes evidence.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
