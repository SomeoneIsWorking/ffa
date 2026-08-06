---
id: 22
title: IPS expansion padded with $ff instead of $00 — DX image ran but rendered garbage
status: resolved
symptom: The DX colour image booted, ran its game logic correctly (right map, right entity table, 55/64 CGB palettes programmed) and rendered a frozen mess
tags: ips,dx,bug
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** src/core/ips.cpp extended an expanding image with $ff. Standard IPS appliers (Lunar IPS, Flips) pad with **$00**. $ff is the erased-flash convention and is wrong here. The DX patch grows the ROM from 256 KiB to 1 MiB, so every byte of the new 768 KiB that no record covered was $ff instead of $00 — and the hack's new banks read that as data.

**Why the earlier checks all passed:**
- The header checksum validated, because the header lives in the BASE region and cannot see the expansion.
- The game logic ran perfectly (correct map, correct entity table), because bank 0 is also in the base region.
- My 'expected' DX sha1 was CIRCULAR — computed by the same faulty applier — so it agreed with itself.

**How it was caught:** running the image through SameBoy's own headless tester (third_party/SameBoy, `make tester`), which produced the SAME garbage. That exonerated the integration and pointed at the image. Then applying with $00 padding rendered the title screen perfectly.

**Correct DX sha1 is now 1ef57a4e566ad2339ed0a66389f838752df9c071** (was f47e6ca7...). Tested: core_tests asserts the extension gap is $00.
