---
id: C092
kind: claim
status: holds
created: 2026-08-25
tags: window,text,ui,re
---

## Claim

FFA presents its status window and dialogs through the hardware window layer, and every pixel of it is reconstructible from observed writes plus ROM tables: (1) window content tiles are written to _SCRN1 ($9C00) at content offset (screenTileRow - (wVideoWY>>3))*32 + column, standard 32-tile stride, by storeTileAatScreenPositionDE (00:$3891) whose window branch lands in storeBatHLinVRAM (00:$1d71, 'ld A,[HL]; ld [HL],B' after an LCD-mode wait) or storeDEinVRAM; rows above WY>>3 route to the room BG instead (tilePositionToWindowVRAMaddress 00:$38bb: wVideoWY $c0a9 >>3, early 'cp (WY>>3)-1, row; ret NC'); (2) text characters map to font tiles by 'xor $80' (drawText 00:$3777), border tiles $77-$7f in wDialogBorderTile, dialog geometry in wDialogX/Y/W/H ($d4a7) and wDialogType ($d84a); (3) the game saves covered BG content in wWindowBackgroundSaveBuffer ($d4ab) and restores it on close. The writes are DIRECT VRAM stores, not the wBackgroundRenderRequest queue, so the port's semantic mirror must observe the two store instructions' (HL, value) - the NativeObjAtlas pattern - not read VRAM.

## Evidence

third_party/FFA-Disassembly bank00.asm storeTileAatScreenPositionDE/tilePositionToWindowVRAMaddress/storeBatHLinVRAM/drawText, bank02_player_menus.asm drawWindow/drawDialogCenterLine (border tiles $7a/$7f/$7b), rom.sym wVideoWY $c0a9, wDialogX $d4a7, wWindowBackgroundSaveBuffer $d4ab. Address ground truth per the byte-identical gate.

## What would falsify it

a window-content write that bypasses both store routines (e.g. an unrolled inline VRAM store elsewhere), or a window tilemap outside _SCRN1, or text tiles whose numbers are not char^80
