---
id: 31
title: Diorama rendered as flat invented colours, and DMG rendered black
status: resolved
symptom: The first diorama screenshots looked terrible: muddy olive blocks, dark, tiny black sprites
tags: render,colour
created: 2026-08-06
updated: 2026-08-06
---

Three separate causes, all mine.

1. **Invented colour instead of the game art.** Each cell was filled with ONE colour picked from its palette (index 1, chosen by eye). That throws away the artwork entirely and turns a detailed tileset into flat boxes. Fixed by texturing the geometry with the actual tiles: the atlas stores colour INDICES 0-3 and the shader looks the colour up per pixel from the cell palette, so all 8 BG palettes work from one atlas. Distinct colours in a frame went from 72 to 319.

2. **No GBC colour correction.** Raw BGR555 straight out of palette RAM is not what the handheld displayed; used linearly it comes out dark and grey-green. Applying the standard GBC correction plus a gamma lift is what makes it look like the game.

3. **DMG rendered black.** The palette source was chosen by testing `bg.size() >= 64`. A DMG machine still exposes 64 bytes of CGB palette RAM — all zeros — so the check passed and every colour resolved to black. Fixed by keying off the machine MODEL and, on DMG, reading the real BGP/OBP0 registers.

The third is the instructive one: a capacity check standing in for a content check. The buffer existed, so the code believed the data did.
