---
id: 21
title: DX colour image renders garbled though its game logic runs correctly
status: partial
symptom: The DX image's title screen is a frozen mess of red blocks and text fragments, identical at frames 300/1200/5000, while the base ROM on the same CGB machine renders perfectly
tags: dx,cgb,render
created: 2026-08-06
updated: 2026-08-06
---

**Ruled out (do not re-test):**
- *Our CGB support.* The base ROM run with --cgb renders its title screen perfectly and in colour. The CGB model, SameBoy's CGB boot ROM, the rgb_encode callback and the framebuffer path are all fine.
- *A bad patch application.* The patched image's HEADER checksum computes $f7 and stores $f7 — that is the one the boot ROM enforces. The global checksum mismatch is normal for hacks and nothing checks it. Header says CGB-only $c0, MBC5 $1b, 1 MiB, 8 KiB SRAM.
- *A crash.* The game logic is running: the state view reports map $07 room (1,1) — the title map, same as the DMG run — with the same parked entity table. WRAM symbol addresses still hold on the DX image.

**So:** logic fine, picture wrong. Remaining suspects, untested: the hack depending on the real Nintendo CGB boot ROM's VRAM/HRAM hand-off (SameBoy's is a reimplementation); the patch targeting a different base revision than md5 24cd3bdf; or a CGB feature (VRAM bank 1 attributes, HDMA) the hack drives in a way this configuration mishandles.

**Consequence:** DX palettes are NOT a trustworthy colour source yet. 55/64 palette entries ARE being programmed and can be dumped with --dump-palettes, but nothing should be built on them until the picture is right.

## The reported symptom does not reproduce (2026-10-04)

Measured, not argued:

- DX frames 300, 1200 and 5000 are **byte-identical to each other** — so yes, the DX image is frozen.
- But its **ink mask agrees with the base ROM's own picture on 22659 of 23040 pixels (98.35 %)**. The 381
  differing pixels are colour on logo edges.
- **The vertical streaking is present identically in the DMG capture and the CGB capture of the base ROM**
  (`title-base.png` against `title-base-cgb.png`), so it is not the DX colour path at all.

So this issue's premise — "DX palettes are NOT a trustworthy colour source" — is **falsified**: the path
is pixel-exact against SameBoy on six rooms, and the palette sentinel is block `$ea` (issue 0051). What
remains unexplained is the streaking, which is a capture/presentation question present in **both** images.
Its cause was **not recovered** and is recorded as an open question rather than guessed at.
